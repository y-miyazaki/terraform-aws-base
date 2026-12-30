#!/bin/bash
#######################################
# Description:
#   Sourced library for scripts/db: downloads an artifact and installs it only when its
#   SHA-256 matches the value pinned here. A URL without a pinned value is refused, so
#   changing a version without updating the table fails loudly instead of running
#   an unverified jar.
#
# Design Rules:
#   - The table in pinned_sha256 is the only place that holds the digests; it is keyed
#     by the exact download URL.
#   - The versions below are the only definition for scripts/db; the pinned URLs stay literal, so a version
#     bump without a new digest is refused. Renovate bumps the versions; for a JDBC or SDK jar, run
#     scripts/self/ci/update_jar_checksums.sh afterwards (Renovate cannot compute those digests)
#   - A file already on disk is trusted only when is_pinned_file confirms its digest; otherwise
#     the caller downloads it again.
#   - A download goes to <dest>.part and is moved into place only after the digest
#     matches, so a partial or tampered file never remains at the destination.
#   - Requires log helpers from scripts/lib/all.sh (error_exit) to be sourced first.
#
#######################################

# Keep equal to the input defaults of .github/workflows/cd-aws-schemaspy.yaml (checked by tool-version-alignment.bats)
AWS_SDK_CORE_VERSION="1.12.529"
JDBC_VERSION_MYSQL="9.1.0"
JDBC_VERSION_POSTGRESQL="42.7.5"
JDBC_VERSION_REDSHIFT="2.1.0.32"
# Release tag: Renovate looks the digest up by tag
# shellcheck disable=SC2034 # read by the scripts that source this library
SCHEMASPY_DEFAULT_TAG="v7.0.2"

#######################################
# artifact_url: Print the download URL of a JAR at its pinned version
#
# Globals:
#   AWS_SDK_CORE_VERSION, JDBC_VERSION_MYSQL, JDBC_VERSION_POSTGRESQL, JDBC_VERSION_REDSHIFT
#
# Arguments:
#   $1 - aws-sdk-core, mysql, pgsql or redshift
#
# Outputs:
#   The URL on stdout
#
# Returns:
#   0 on success, 1 for an unknown name
#######################################
function artifact_url {
    case "$1" in
        aws-sdk-core) echo "https://repo1.maven.org/maven2/com/amazonaws/aws-java-sdk-core/${AWS_SDK_CORE_VERSION}/aws-java-sdk-core-${AWS_SDK_CORE_VERSION}.jar" ;;
        mysql) echo "https://repo1.maven.org/maven2/com/mysql/mysql-connector-j/${JDBC_VERSION_MYSQL}/mysql-connector-j-${JDBC_VERSION_MYSQL}.jar" ;;
        pgsql) echo "https://jdbc.postgresql.org/download/postgresql-${JDBC_VERSION_POSTGRESQL}.jar" ;;
        redshift) echo "https://s3.amazonaws.com/redshift-downloads/drivers/jdbc/${JDBC_VERSION_REDSHIFT}/redshift-jdbc42-${JDBC_VERSION_REDSHIFT}.jar" ;;
        *) return 1 ;;
    esac
}

#######################################
# download_file: Download a pinned artifact and verify its SHA-256
#
# Globals:
#   None
#
# Arguments:
#   $1 - url (must be listed in pinned_sha256)
#   $2 - dest
#
# Outputs:
#   None
#
# Returns:
#   Exits via error_exit when the URL is not pinned, the download fails or the digest differs
#   0 on success
#######################################
function download_file {
    local url="$1"
    local dest="$2"
    local part="${dest}.part"
    local expected actual

    expected="$(pinned_sha256 "${url}")" \
        || error_exit "No pinned SHA-256 for ${url} (add it to pinned_sha256 in scripts/db/lib/pinned_download.sh)"
    if [[ -f ${dest} ]]; then
        log "WARN" "Replacing ${dest}: it does not match the pinned SHA-256 (or a forced reinstall was requested)"
    fi
    if ! curl -fsSL "${url}" -o "${part}"; then
        rm -f "${part}"
        error_exit "Failed to download: ${url}"
    fi
    actual="$(sha256_of "${part}")" || {
        rm -f "${part}"
        error_exit "No sha256sum or shasum available to verify: ${url}"
    }
    if [[ ${actual} != "${expected}" ]]; then
        rm -f "${part}"
        error_exit "SHA-256 mismatch for ${url}: expected ${expected}, got ${actual}"
    fi
    mv "${part}" "${dest}"
}

#######################################
# is_pinned_file: Check that an existing file matches the pinned SHA-256 of a URL
#
# Globals:
#   None
#
# Arguments:
#   $1 - url the file was downloaded from
#   $2 - file path
#
# Outputs:
#   None
#
# Returns:
#   0 when the file exists and its digest equals the pinned value, 1 otherwise
#   (missing file, unpinned URL or a different digest: the caller downloads again)
#######################################
function is_pinned_file {
    local expected actual

    [[ -f $2 ]] || return 1
    expected="$(pinned_sha256 "$1")" || return 1
    actual="$(sha256_of "$2")" || return 1
    [[ ${actual} == "${expected}" ]]
}

#######################################
# pinned_sha256: Print the pinned SHA-256 of a download URL
#
# Globals:
#   None
#
# Arguments:
#   $1 - url
#
# Outputs:
#   The digest on stdout
#
# Returns:
#   0 when the URL is pinned, 1 otherwise
#######################################
function pinned_sha256 {
    case "$1" in
        "https://repo1.maven.org/maven2/com/amazonaws/aws-java-sdk-core/1.12.529/aws-java-sdk-core-1.12.529.jar")
            echo "db001a0f679d073c78e88189496aa171b9d0673daace17f591068b255d87f707" # pragma: allowlist secret
            ;;
        "https://github.com/schemaspy/schemaspy/releases/download/v7.0.2/schemaspy-app.jar")
            echo "4c7daf1c821071822abdfeb0b72f36f500938d9d4016c3369f5582885f108717" # pragma: allowlist secret
            ;;
        "https://jdbc.postgresql.org/download/postgresql-42.7.5.jar")
            echo "69020b3bd20984543e817393f2e6c01a890ef2e37a77dd11d6d8508181d079ab" # pragma: allowlist secret
            ;;
        "https://repo1.maven.org/maven2/com/mysql/mysql-connector-j/9.1.0/mysql-connector-j-9.1.0.jar")
            echo "8776e2ebc46072c9a47ea59d98298c4273bd9f16a7b26b5dfa4744535aa26c62" # pragma: allowlist secret
            ;;
        "https://s3.amazonaws.com/redshift-downloads/drivers/jdbc/2.1.0.32/redshift-jdbc42-2.1.0.32.jar")
            echo "9394ccfc25ef34176677749d2817eacd0a56acf0e2339cb04a292da265a78364" # pragma: allowlist secret
            ;;
        *)
            return 1
            ;;
    esac
}

#######################################
# sha256_of: Print the SHA-256 of a file (sha256sum, else shasum)
#
# Globals:
#   None
#
# Arguments:
#   $1 - file path
#
# Outputs:
#   The digest on stdout
#
# Returns:
#   0 on success, 1 when neither tool is available
#######################################
function sha256_of {
    local out
    if command -v sha256sum > /dev/null 2>&1; then
        out="$(sha256sum "$1")" || return 1
    elif command -v shasum > /dev/null 2>&1; then
        out="$(shasum -a 256 "$1")" || return 1
    else
        return 1
    fi
    echo "${out%% *}"
}
