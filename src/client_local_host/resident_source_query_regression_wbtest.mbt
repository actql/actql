///|
let source_query_original_environment : String =
  #|{"command_contracts":[],"connector_capabilities":[{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"}],"connector_catalogs":[{"catalog_cid":"sha256:71498e8a82b1fe64683daf4a0b2e9fa9e4cc8a5e02ab801e42520fb27460ea4a","commands":[],"connector_id":"crm/main","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]},{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"evidence_bundle_cid":"sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d","host_policy_profile":{"capacity":{"max_aggregate_array_items":10000,"max_artifact_bytes":10000,"max_artifact_rows":10000,"max_effect_items":10000,"max_graph_input_edges":10000,"max_graph_input_nodes":10000,"max_graph_output_rows":10000,"max_graph_paths":10000,"max_infer_items":10000,"max_model_input_tokens_per_item":10000,"max_model_request_bytes_per_item":10000,"max_model_total_duration_ms":10000,"max_nested_value_bytes":10000,"max_nested_value_depth":10000,"max_relation_output_rows":10000,"max_temporal_matches_per_key":10000,"max_temporal_output_rows":10000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:6b7f55c5a13eb57ce8c6b54d8b77abd5854b47ec29c461530bd0ad4274d097d8","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:b257547d26294b5e2f7131d760d54cb8e6783fb8f44504e59c4f8917211387fb","row_mapping":{"Name":{"field":"id","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"number"},"Name":{"nullable":true,"type":"number"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:c000fb12383456a0e123e74501d164b96bb886251dbb44f301661070321be8e0","version":"fixture-v1","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_data_policy_cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"}],"source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}],"version":"actql-check-environment/0.1"}

///|
let source_query_original_registry : String =
  #|{"REL.select":{"inputs":["relation"],"output":"relation"},"REL.where":{"inputs":["relation"],"output":"relation"},"REL.assert_all":{"inputs":["relation"],"output":"relation"},"REL.assert_unique":{"inputs":["relation"],"output":"relation"},"REL.derive":{"inputs":["relation"],"output":"relation","execution_extensions":{"ordered_bindings":{"file":"spec/contracts/actql-aoa.json","pointer":"/execution_contracts/REL.derive.ordered","cid":"sha256:d36be822404277d0d5b9550bd856ecec605e99b3d6942915007ac7bd2c58ca57"}}},"REL.orderByStable":{"inputs":["relation"],"output":"relation"},"REL.limit":{"inputs":["relation"],"output":"relation"},"REL.topk":{"inputs":["relation"],"output":"relation"},"REL.window.fixed":{"inputs":["relation"],"output":"relation"},"REL.window.sliding":{"inputs":["relation"],"output":"relation"},"REL.window.project":{"inputs":["relation"],"output":"relation"},"REL.window.lag":{"inputs":["relation"],"output":"relation"},"REL.watermark":{"inputs":["relation"],"output":"relation"},"REL.pivot":{"inputs":["relation"],"output":"relation"},"REL.unpivot":{"inputs":["relation"],"output":"relation"},"REL.unnest":{"inputs":["relation"],"output":"relation"},"REL.dedupeRows":{"inputs":["relation"],"output":"relation"},"REL.json.pick":{"inputs":["relation"],"output":"relation"},"REL.join":{"inputs":["relation","relation"],"output":"relation"},"REL.groupBy":{"inputs":["relation"],"output":"relation"},"REL.distinct":{"inputs":["relation"],"output":"relation"},"REL.unionAll":{"inputs":["relation","relation"],"output":"relation"},"REL.except_rows":{"inputs":["relation","relation"],"output":"relation"},"REL.intersect_rows":{"inputs":["relation","relation"],"output":"relation"},"REL.cross_join":{"inputs":["relation","relation"],"output":"relation"},"REL.topk_partitioned":{"inputs":["relation"],"output":"relation"},"REL.analytic":{"inputs":["relation"],"output":"relation"},"SGA.normalize":{"inputs":["graph"],"output":"graph"},"SGA.reachable":{"input_alternatives":[["graph"],["graph","relation"]],"output":"relation"},"SGA.bounds_check":{"inputs":["graph"],"output":"relation"},"SGA.degree_metrics":{"inputs":["graph"],"output":"relation"},"SGA.apply_delta":{"inputs":["graph","relation"],"output":"graph"},"SGA.diff":{"inputs":["graph","graph"],"output":"relation"},"SGA.graft":{"inputs":["graph","graph"],"output":"graph"},"SGA.union_structural":{"finite_inputs":{"repeated_input":"graph","minimum_inputs":2},"output":"graph"},"SGA.diff_structural":{"inputs":["graph","graph"],"output":"graph"},"SGA.match_nodes":{"inputs":["graph"],"output":"relation"},"SGA.match_edges":{"inputs":["graph"],"output":"relation"},"SGA.traverse":{"input_alternatives":[["graph"],["graph","relation"]],"output":"relation"},"SGA.shortest_path":{"input_alternatives":[["graph"],["graph","relation"],["graph","relation","relation"]],"output":"relation"},"SGA.components":{"inputs":["graph"],"output":"relation"},"SGA.subgraph":{"input_alternatives":[["graph"],["graph","relation"]],"output":"graph"},"SGA.equal":{"inputs":["graph","graph"],"output":"relation"},"SGA.mean_structural":{"finite_inputs":{"repeated_input":"graph","minimum_inputs":1},"output":"graph"},"TEA.window.fixed_label":{"inputs":["event_stream"],"output":"event_stream"},"TEA.window.sliding_assign":{"inputs":["event_stream"],"output":"event_stream"},"TEA.watermark.label":{"inputs":["event_stream"],"output":"event_stream"},"TEA.window.session_assign":{"inputs":["event_stream"],"output":"event_stream"},"TEA.dedupe":{"inputs":["event_stream"],"output":"event_stream"},"TEA.join.asof":{"inputs":["event_stream","relation"],"output":"relation"},"TEA.sequence.match":{"inputs":["event_stream"],"output":"relation"},"TEA.time_series":{"inputs":[],"output":"relation"},"TEA.join.interval":{"inputs":["relation","relation"],"output":"relation"},"VEC.normalize_l2":{"inputs":["vector_set"],"output":"vector_set"},"VEC.score_sort":{"inputs":["vector_set"],"output":"vector_set"},"VEC.knn_join":{"inputs":["vector_set","vector_set"],"output":"relation"},"VEC.pool":{"inputs":["vector_set"],"output":"vector_set"},"VEC.merge_rankings":{"policy_inputs":{"max":{"inputs":["relation","relation"]},"weighted_sum":{"inputs":["relation","relation"]},"rrf":{"repeated_input":"relation","minimum_inputs":2}},"output":"relation"},"BRIDGE.graph.to_edge_rows":{"inputs":["graph"],"output":"relation"},"BRIDGE.graph.to_node_rows":{"inputs":["graph"],"output":"relation"},"BRIDGE.rows.to_graph":{"finite_inputs":{"repeated_input":"relation","minimum_inputs":0},"output":"graph","execution_contract":{"file":"spec/contracts/actql-aoa.json","pointer":"/execution_contracts/BRIDGE.rows.to_graph","cid":"sha256:1c871512fceef5e68415511a2fe40a62df2c287fb31360edca749b3f13921113"}},"BRIDGE.events.to_rows":{"inputs":["event_stream"],"output":"relation"},"BRIDGE.rows.to_events":{"inputs":["relation"],"output":"event_stream"},"BRIDGE.vectors.to_rows":{"inputs":["vector_set"],"output":"relation"},"BRIDGE.rows.to_vectors":{"inputs":["relation"],"output":"vector_set"},"EFFECT.plan":{"inputs":["relation"],"output":"relation"},"REL.values":{"inputs":[],"output":"relation","execution_contract":{"file":"spec/contracts/actql-aoa.json","pointer":"/execution_contracts/REL.values","cid":"sha256:acdc65097f478d6b14126eb2d2e1bdd8df5893de923b3f9db7412b73b4a318fe"}},"ACTQL.expression_fragment/0.1":{"inputs":["relation"],"output":"relation","execution_contract":{"file":"spec/contracts/actql-aoa.json","pointer":"/execution_contracts/ACTQL.expression_fragment~10.1","cid":"sha256:5041f5fb5d612d2db5a86b9aa4d6a47e5644b524db88cdebbc27923957b77736"}},"TEA.calendar.bucket":{"inputs":["relation"],"output":"relation","execution_contract":{"file":"spec/contracts/actql-aoa.json","pointer":"/execution_contracts/TEA.calendar.bucket","cid":"sha256:8cbb70e4edcd1dd29deee777b44b3f09b9cee337b5495944ca895fa3065b6227"}},"TEA.calendar.series":{"inputs":[],"output":"relation","execution_contract":{"file":"spec/contracts/actql-aoa.json","pointer":"/execution_contracts/TEA.calendar.series","cid":"sha256:8070a5fa9b6177df0d407b474a2b34aff2ecde9cf9c5b726191f7bd908a4dc83"}}}

///|
let source_query_original_values : String =
  #|{"version":"actql-rel-values-execution/0.1","operation":"REL.values","inputs":[],"output":"relation","dependencies":{"canonical_value_contract":{"path":"spec/contracts/actql-protocol-schemas.json","pointer":"/schemas/canonical_value_contract","cid":"sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1"}},"params_schema":{"$schema":"https://json-schema.org/draft/2020-12/schema","$id":"https://smooth.dev/schemas/actql/rel-values-params-0.1.json","type":"object","additionalProperties":false,"required":["schema","rows"],"properties":{"schema":{"type":"object","minProperties":1,"propertyNames":{"pattern":"^(?!__cid$)(?!__actql_)(?![\\s\\S]*\\.)(?=[\\s\\S]*\\S)[\\s\\S]+$"},"additionalProperties":{"$ref":"#/$defs/value_contract"}},"rows":{"type":"array","items":{"type":"object","additionalProperties":{"$ref":"#/$defs/wire_value"}}}},"$defs":{"value_contract":{"oneOf":[{"type":"object","additionalProperties":false,"required":["type","nullable","precision","scale"],"properties":{"type":{"const":"decimal"},"nullable":{"type":"boolean"},"precision":{"type":"integer","minimum":1,"maximum":38},"scale":{"type":"integer","minimum":0,"maximum":38}},"allOf":[{"if":{"properties":{"precision":{"const":1}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":1}}}},{"if":{"properties":{"precision":{"const":2}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":2}}}},{"if":{"properties":{"precision":{"const":3}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":3}}}},{"if":{"properties":{"precision":{"const":4}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":4}}}},{"if":{"properties":{"precision":{"const":5}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":5}}}},{"if":{"properties":{"precision":{"const":6}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":6}}}},{"if":{"properties":{"precision":{"const":7}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":7}}}},{"if":{"properties":{"precision":{"const":8}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":8}}}},{"if":{"properties":{"precision":{"const":9}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":9}}}},{"if":{"properties":{"precision":{"const":10}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":10}}}},{"if":{"properties":{"precision":{"const":11}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":11}}}},{"if":{"properties":{"precision":{"const":12}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":12}}}},{"if":{"properties":{"precision":{"const":13}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":13}}}},{"if":{"properties":{"precision":{"const":14}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":14}}}},{"if":{"properties":{"precision":{"const":15}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":15}}}},{"if":{"properties":{"precision":{"const":16}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":16}}}},{"if":{"properties":{"precision":{"const":17}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":17}}}},{"if":{"properties":{"precision":{"const":18}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":18}}}},{"if":{"properties":{"precision":{"const":19}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":19}}}},{"if":{"properties":{"precision":{"const":20}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":20}}}},{"if":{"properties":{"precision":{"const":21}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":21}}}},{"if":{"properties":{"precision":{"const":22}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":22}}}},{"if":{"properties":{"precision":{"const":23}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":23}}}},{"if":{"properties":{"precision":{"const":24}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":24}}}},{"if":{"properties":{"precision":{"const":25}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":25}}}},{"if":{"properties":{"precision":{"const":26}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":26}}}},{"if":{"properties":{"precision":{"const":27}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":27}}}},{"if":{"properties":{"precision":{"const":28}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":28}}}},{"if":{"properties":{"precision":{"const":29}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":29}}}},{"if":{"properties":{"precision":{"const":30}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":30}}}},{"if":{"properties":{"precision":{"const":31}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":31}}}},{"if":{"properties":{"precision":{"const":32}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":32}}}},{"if":{"properties":{"precision":{"const":33}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":33}}}},{"if":{"properties":{"precision":{"const":34}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":34}}}},{"if":{"properties":{"precision":{"const":35}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":35}}}},{"if":{"properties":{"precision":{"const":36}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":36}}}},{"if":{"properties":{"precision":{"const":37}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":37}}}},{"if":{"properties":{"precision":{"const":38}},"required":["precision"]},"then":{"properties":{"scale":{"maximum":38}}}}]},{"type":"object","additionalProperties":false,"required":["type","nullable"],"properties":{"type":{"const":"string"},"nullable":{"type":"boolean"},"min_length":{"type":"integer","minimum":0,"maximum":9007199254740991},"max_codepoints":{"type":"integer","minimum":0,"maximum":9007199254740991},"max_utf8_bytes":{"type":"integer","minimum":0,"maximum":9007199254740991},"enum":{"type":"array","items":{"type":"string"}}}},{"type":"object","additionalProperties":false,"required":["type","nullable"],"properties":{"type":{"enum":["number","boolean","timestamp","date"]},"nullable":{"type":"boolean"}}},{"type":"object","additionalProperties":false,"required":["type","nullable","items"],"properties":{"type":{"const":"array"},"nullable":{"type":"boolean"},"items":{"$ref":"#/$defs/value_contract"},"max_items":{"type":"integer","minimum":0,"maximum":9007199254740991}}},{"type":"object","additionalProperties":false,"required":["type","nullable","additional_properties","fields"],"properties":{"type":{"const":"object"},"nullable":{"type":"boolean"},"additional_properties":{"const":false},"fields":{"type":"object","propertyNames":{"pattern":"^(?!__cid$)(?!__actql_)(?![\\s\\S]*\\.)(?=[\\s\\S]*\\S)[\\s\\S]+$"},"additionalProperties":{"$ref":"#/$defs/value_contract"}}}},{"type":"object","additionalProperties":false,"required":["type","nullable","dimensions","element_type"],"properties":{"type":{"const":"vector"},"nullable":{"type":"boolean"},"dimensions":{"type":"integer","minimum":1},"element_type":{"const":"f32"}}},{"type":"object","required":["type","nullable"],"additionalProperties":false,"properties":{"type":{"const":"int64"},"nullable":{"type":"boolean"}}},{"type":"object","required":["type","nullable"],"additionalProperties":false,"properties":{"type":{"const":"bytes"},"nullable":{"type":"boolean"}}}]},"wire_value":{"oneOf":[{"type":["null","boolean","number","string"]},{"type":"array","items":{"$ref":"#/$defs/wire_value"}},{"type":"object","additionalProperties":{"$ref":"#/$defs/wire_value"}}]}}},"semantics":{"schema_form":"nonempty_field_map_of_complete_checked_constructible_contracts","cells":"bound_typed_wire_values_without_cell_wrappers","quotation":"remove_exact_singleton_literal_once_before_execution_params","parameter_resolution":"resolve_only_authored_cell_root_holes_before_execution_params","business_objects":"never_reinterpret_param_or_literal_members","row_fields":"exact_declared_set_including_nullable_fields","values":"recursive_declared_type_admission_without_cast_repair_or_rounding","strings":"preserve_well_formed_unicode_scalar_sequence_without_NFC_or_line_break_repair","object_member_names":"NFC_then_LF_reject_noncanonical_names_and_collisions","string_extents":"retained_unicode_scalars_and_UTF8_bytes","text_enumeration":"exact_original_vector_membership_intersected_with_retained_extents_preserve_nullable_and_empty_duplicates_order_no_constraint_stripping_or_authority","decimal":"canonical_fixed_scale_string_under_declared_precision_and_scale","int64":"canonical_signed_decimal_String_in_full_signed64_range_distinct_logical_type_no_JSON_Number_or_implicit_coercion","empty_rows":"retain_declared_schema","row_order":"retain_occurrence_order","row_multiplicity":"retain_all_occurrences","object_key_order":"canonical_utf16_order_not_row_order","publication":"validate_all_rows_and_resolved_limits_before_publication","recursive_resources":{"selected_root_types":["array","object","vector"],"bytes":"sum_canonical_typed_wire_cell_bytes_across_all_occurrences_including_null_without_double_counting_nested_containers","byte_exclusions":["scalar_typed_cells","row_keys","row_wrappers","rows_wrapper","schema"],"host_byte_ceiling":"max_nested_value_bytes","depth":"declared_cell_type_scalar_0_vector_1_array_1_plus_items_object_1_plus_max_fields","depth_excludes":["row_wrapper","rows_wrapper"],"host_depth_ceiling":"max_nested_value_depth","empty_or_null":"type_depth_still_checked_zero_selected_cells_have_zero_bytes","failure":"atomic_before_any_consumer_without_truncation"},"unsupported_backend":"reject_runnable_plan_without_exact_registered_contract_support","byte_values":"^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/][AQgw]==|[A-Za-z0-9+/]{2}[AEIMQUYcgkosw048]=)?(?![\\s\\S])"}}

///|
let source_query_original_fragment : String =
  #|{"version":"actql-expression-fragment-execution/0.1","operation":"ACTQL.expression_fragment/0.1","inputs":["relation"],"output":"relation","dependencies":{"expression_contract":{"file":"spec/contracts/actql-expressions.json","pointer":"","cid":"sha256:a069a6f15af6839329f64987bc41308ede21a8fee9a8c23dbfb6e4b6d082260f"},"fragment_schema":{"file":"spec/contracts/actql-expressions.json","pointer":"/schemas/fragment","cid":"sha256:e8b5df8e6c297319cb4fb667a7674e9dd39cff339b3717921d0086af862ea929"}},"params_schema":{"$schema":"https://json-schema.org/draft/2020-12/schema","$id":"urn:actql:expression-fragment-params:0.1","type":"object","additionalProperties":false,"required":["fragment"],"properties":{"fragment":{"$ref":"urn:actql:expression-fragment:0.1"}}},"semantics":{"schema_resolution":"resolve_fragment_schema_from_exact_pinned_dependency_without_network_lookup","local_source":"exactly_one_request_pipeline_source_named_input","admission":"regenerate_and_compare_sealed_fragment_under_pinned_expression_contract_before_evaluation","fragment_identity":"hash_complete_canonical_fragment_excluding_only_root_fragment_cid","retained_material":"retain_opcode_and_complete_fragment_in_canonical_composition","inner_graph":"not_a_standalone_execution_artifact","carrier_projection":"validation_witness_only_never_hashed_executed_or_used_as_type_evidence","obligations":"enforce_fragment_input_root_output_limits_demands_and_runtime_checks","backend":"reject_execution_without_support_for_exact_contract_and_all_used_extensions","authority":"registration_does_not_establish_program_completion_or_execution_permission"}}

///|
let source_query_original_document : String =
  #|{"id":"source-compute","results":{"answer":{"from":{"result":"r","stage":"compute"}}},"stages":[{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"r":{"fields":["id"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id > 0"},{"as":"captured","select":["id"]}]},{"id":"compute","inputs":{"x":{"result":{"result":"r","stage":"acquire"}}},"results":{"r":{"fields":["id"],"from":"out"}},"steps":[{"filter":"id > 2"},{"as":"out","select":["id"]}]}],"version":"actql/0.1"}

///|
// Portable reproduction of the original Native fixture's logical Query boundary.
// No Native library, Source I/O, Provider, changed limit or replacement identity.
test "original resident Source Query preparation retains its common checked requirement" {
  guard @publication_host.admit_client_check_environment(
      source_query_original_environment,
      "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    )
    is Some(environment) else {
    fail("original Source environment admission")
  }
  let prepared = match
    @publication_host.prepare_effect_free_client_program(
      source_query_original_document,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(_) => fail("original Source checked Program preparation")
  }
  match
    prepare_local_query_requirement(
      prepared,
      0,
      0,
      prepare_installed_sequence_contracts(
        source_query_original_registry,
        source_query_original_values,
        Some(source_query_original_fragment),
        None,
      ).unwrap(),
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    ) {
    Ok(_) => ()
    Err(Sequences) => fail("original Source.Query.Sequences")
    Err(MissingStage) => fail("original Source.Query.MissingStage")
    Err(Requirement(@publication_host.Acquisition(_))) =>
      fail("original Source.Query.Requirement.Acquisition")
    Err(Requirement(@publication_host.Sequence(_))) =>
      fail("original Source.Query.Requirement.Sequence")
    Err(Requirement(@publication_host.Material(_))) =>
      fail("original Source.Query.Requirement.Material")
    Err(Requirement(@publication_host.Requirement(_))) =>
      fail("original Source.Query.Requirement.Requirement")
  }
}

///|
test "Source Query requirements follow the admitted capture occurrences" {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let program =
    #|{"version":"actql/0.1","id":"two-source-occurrences","stages":[{"id":"first","inputs":{"rows":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > 0"},{"as":"capture","select":["id"]}],"results":{"r":{"from":"capture","fields":["id"]}}},{"id":"second","inputs":{"rows":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > 2"},{"as":"capture","select":["id"]}],"results":{"r":{"from":"capture","fields":["id"]}}}],"results":{"first":{"from":{"stage":"first","result":"r"}},"second":{"from":{"stage":"second","result":"r"}}}}
  let prepare = () => {
    @publication_host.prepare_effect_free_client_program(
      program,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
  }
  let prepared = prepare()
  let occurrences = @publication_host.select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(occurrences),
    2,
  )
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let requirement_at = (program, slot) => {
    prepare_local_query_occurrence_requirement(
      program,
      occurrences,
      slot,
      contracts,
      contracts.original.values_body,
      contracts.original.fragment_body,
      contracts.original.ordered_body,
    )
  }
  let first = requirement_at(prepared, 0).unwrap()
  let second = requirement_at(prepared, 1).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  for index, requirement in [first, second] {
    guard @publication_host.client_direct_acquisition_binding_at(
        occurrences, index,
      )
      is Some(@publication_host.CaptureTask(task)) else {
      fail("original checked Source acquisition task")
    }
    let sequence = @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    )
    assert_true(
      physical_equal(
        @query.query_sequence_owner(sequence),
        @strategy.graph_task_owner(graph, task).unwrap(),
      ),
    )
  }
  assert_eq(
    @planning.query_requirement_source(first),
    @planning.query_requirement_source(second),
  )
  assert_true(
    @publication_host.client_query_requirement_matches_program(
      prepared, 0, 0, first,
    ),
  )
  assert_true(
    @publication_host.client_query_requirement_matches_program(
      prepared, 1, 0, second,
    ),
  )
  assert_false(
    @publication_host.client_query_requirement_matches_program(
      prepared, 0, 0, second,
    ),
  )
  assert_true(requirement_at(prepare(), 0) is Err(Sequences))
  assert_true(requirement_at(prepared, 2) is Err(MissingStage))
}

///|
fn resident_source_regression_publication() -> (
  @checked.CheckEnvironment,
  String,
  @source_publication.PreparedPublishedQueryEnvironment,
) {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[{\"name\":\"records\",\"sourceRef\":\"connector://crm/main/r#v\"," +
    "\"sourceViewContractCid\":\"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3\"," +
    "\"schemaContractCid\":\"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4\"}]}"
  let publication = @source_publication.prepare_published_query_environment(
    environment, wire,
  ).unwrap()
  (environment, wire, publication)
}

///|
test "resident Source CTE keeps the original undeclared parameter cause" {
  let (environment, _, publication) = resident_source_regression_publication()
  let parsed = @frontend.parse_query(
    "WITH copied AS (FROM records |> WHERE amount >= @minimum |> SELECT id) FROM copied |> SELECT id",
    @frontend.Text,
  ).unwrap()
  let limits = @publication_host.client_program_query_lowering_limits(
    @publication_host.client_standard_program_preparation_limits(),
  )
  let outcome = @source_publication.lower_prepared_published_parsed_query(
    publication,
    environment,
    parsed,
    None,
    public_primary=true,
    limits=Some(limits),
  )
  guard outcome is Err(Frontend(issue)) else {
    fail("The original Source CTE must reach the published frontend refusal")
  }
  guard issue
    is QueryLowering(
      BindingPreparationSource(
        SourceProgram(
          Program(
            Pipeline(
              _,
              {
                kind: Operation(
                  Expression(UnknownParameter("minimum"))
                  | UnknownParameter("minimum"),
                ),
                ..
              },
            ),
          ),
        ),
        _,
      ),
    ) else {
    fail("The original Source CTE must retain its typed undeclared parameter")
  }
  assert_eq(
    @local_preparation.client_query_frontend_submission_problem(issue),
    Some(
      (
        @publication_host.client_authored_query_parameter_problem, "invalid_input",
      ),
    ),
  )
}

///|
fn check_visible_resident_refusal(
  text : String,
  expected : (String, String),
) -> @frontend.Issue raise {
  let (environment, _, publication) = resident_source_regression_publication()
  let parsed = @frontend.parse_query(text, @frontend.Text).unwrap()
  let limits = @publication_host.client_program_query_lowering_limits(
    @publication_host.client_standard_program_preparation_limits(),
  )
  let outcome = @source_publication.lower_prepared_published_parsed_query(
    publication,
    environment,
    parsed,
    None,
    public_primary=true,
    limits=Some(limits),
  )
  guard outcome is Err(Frontend(issue)) else {
    fail("expected a typed resident query refusal")
  }
  let problem = @local_preparation.client_query_frontend_submission_problem(
    issue,
  ).unwrap()
  assert_eq(problem, expected)
  assert_eq(
    @publication_host.client_submission_problem_view(problem.0, problem.1),
    ("ClientProgramRejected", "operation_failed"),
  )
  let disclosed = @publication_host.client_submission_problem_after_source_visibility(
    problem,
  ).unwrap()
  assert_eq(
    @publication_host.client_submission_problem_view(disclosed.0, disclosed.1),
    problem,
  )
  issue
}

///|
test "a resident analytic partition preserves its authored function refusal" {
  let issue = check_visible_resident_refusal(
    "SELECT id, ROW_NUMBER() OVER (PARTITION BY unknown(amount) ORDER BY id) AS pos FROM records WHERE id > 0 ORDER BY id",
    ("ClientProgramImplementationLimit", "implementation_limit"),
  )
  assert_true(
    issue is QueryLowering(Expression({ issue: UnsupportedFunction, .. })),
  )
}

///|
test "a resident window exposes unresolved aggregate order only after Source visibility" {
  let issue = check_visible_resident_refusal(
    "WITH raw AS (SELECT id, COALESCE(amount,0) AS occurred_ms, IF(id <= 2,'a','b') AS cohort, amount FROM records) FROM raw AS r |> row_window(kind:'fixed',time:r.occurred_ms,size:'1m')|> window_group(by:[r.cohort],aggregates:{n:{fn:'count'},total:{fn:'array_agg',field:r.amount,order_by:[{field:r.id,dir:'asc',nulls:'first'}],max_items:4}}) |> SELECT window_start,window_end,cohort,n,total |> ORDER BY window_start,window_end,cohort",
    ("ClientProgramOrderUnresolved", "operation_failed"),
  )
  assert_true(@local_preparation.client_query_order_problem(issue) is Some(_))
}

///|
test "a resident analytic partition rejects a whole object as a key" {
  let (environment, _, publication) = resident_source_regression_publication()
  let sql =
    #|WITH objects AS (SELECT id, CASE WHEN id = 3 THEN @none WHEN id = 5 THEN @empty WHEN id = 1 THEN @b ELSE @a END AS payload, CASE WHEN id = 2 OR id = 3 THEN @oa ELSE @ob END AS other FROM records WHERE id > 0) SELECT ROW_NUMBER() OVER (PARTITION BY payload ORDER BY id) AS pos FROM objects
  let declarations =
    #|{"a":{"type":"object","nullable":true,"fields":{"bucket":{"type":"string","nullable":true}}},"b":{"type":"object","nullable":true,"fields":{"bucket":{"type":"string","nullable":true}}},"none":{"type":"object","nullable":true,"fields":{"bucket":{"type":"string","nullable":true}}},"empty":{"type":"object","nullable":true,"fields":{"bucket":{"type":"string","nullable":true}}},"oa":{"type":"object","nullable":false,"fields":{"bucket":{"type":"string","nullable":false}}},"ob":{"type":"object","nullable":false,"fields":{"bucket":{"type":"string","nullable":false}}}}
  let parsed = @frontend.parse_query(sql, @frontend.Text).unwrap()
  let limits = @publication_host.client_program_query_lowering_limits(
    @publication_host.client_standard_program_preparation_limits(),
  )
  let outcome = @source_publication.lower_prepared_published_parsed_query(
    publication,
    environment,
    parsed,
    Some(declarations),
    public_primary=true,
    limits=Some(limits),
  )
  guard outcome is Err(Frontend(issue)) &&
    issue
    is QueryLowering(
      BindingPreparationSource(
        SourceProgram(
          Program(
            Pipeline(_, { kind: Operation(NotKeyComparable("payload")), .. }),
          ),
        ),
        _,
      ),
    ) else {
    fail("the checked Source CTE must retain the authored object-key refusal")
  }
  let problem = @local_preparation.client_query_frontend_submission_problem(
    issue,
  ).unwrap()
  assert_eq(problem, ("ClientProgramInvalidInput", "invalid_input"))
  assert_eq(
    @publication_host.client_submission_problem_view(problem.0, problem.1),
    ("ClientProgramRejected", "operation_failed"),
  )
  let disclosed = @publication_host.client_submission_problem_after_source_visibility(
    problem,
  ).unwrap()
  assert_eq(
    @publication_host.client_submission_problem_view(disclosed.0, disclosed.1),
    problem,
  )
}
