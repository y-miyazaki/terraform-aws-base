# Include/exclude patterns must match the primary key and every additional filter key.
variables {
  create_auto_schedules = true
  primary_key           = "id"
  source_schedules = {
    a = { id = "i-aaa", name = "batch-server" }
    b = { id = "i-bbb", name = "web-server" }
    c = { id = "i-ccc", name = null }
  }
}

run "exclude_matches_additional_key" {
  command = plan

  variables {
    additional_filter_keys      = ["name"]
    auto_schedules_exclude_list = ["batch"]
  }

  assert {
    condition     = join(",", sort(keys(output.schedules))) == "b,c"
    error_message = "A pattern matching an additional key must exclude the schedule."
  }
}

run "include_matches_either_key" {
  command = plan

  variables {
    additional_filter_keys      = ["name"]
    auto_schedules_include_list = ["web", "ccc"]
  }

  assert {
    condition     = join(",", sort(keys(output.schedules))) == "b,c"
    error_message = "A pattern matching the primary or an additional key must include the schedule."
  }
}

run "primary_key_only_by_default" {
  command = plan

  variables {
    auto_schedules_exclude_list = ["batch"]
  }

  assert {
    condition     = length(output.schedules) == 3
    error_message = "Without additional keys only the primary key is matched."
  }
}
