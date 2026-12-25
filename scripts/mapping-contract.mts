const cid = {type:'string',pattern:'^sha256:[0-9a-f]{64}$'};
const name = {type:'string',minLength:1};
const names = {type:'array',uniqueItems:true,items:name};

const valueSource = {
  oneOf:[
    {type:'object',additionalProperties:false,required:['field','null_behavior'],
      properties:{field:name,null_behavior:{enum:['reject','write_null','omit']}}},
    {type:'object',additionalProperties:false,required:['literal','null_behavior'],
      properties:{literal:{},null_behavior:{enum:['reject','write_null','omit']}}},
  ],
};

export function mappingContractBody() {
  const mapping = {
    schema:{
      type:'object',additionalProperties:false,
      required:[
        'schema','mapping_ref','version','target_ref',
        'connector_manifest_cid','resource_identity_cid',
        'target_schema_identity','target_schema','primary_identity',
        'writable_fields','required_fields','conversions',
        'permission_rules','required_permissions',
        'row_mapping','mapping_contract_cid',
      ],
      properties:{
        schema:{const:'actql.mapping_contract/0.1'},
        mapping_ref:{type:'string',pattern:'^mapping:[A-Za-z0-9][A-Za-z0-9._/-]*\\.v[0-9]+$'},
        version:name,
        target_ref:{type:'string',pattern:'^connector://'},
        connector_manifest_cid:cid,
        resource_identity_cid:cid,
        target_schema_identity:cid,
        target_schema_reference:{type:'object',additionalProperties:false,
          required:['id','version','cid'],
          properties:{id:name,version:name,cid}},
        target_schema:{type:'object'},
        primary_identity:{oneOf:[name,{type:'null'}]},
        writable_fields:names,
        required_fields:names,
        conversions:{type:'array',items:{
          type:'object',additionalProperties:false,
          required:['target_field','source_contract_cid','conversion_law_cid'],
          properties:{target_field:name,source_contract_cid:cid,conversion_law_cid:cid},
        }},
        permission_rules:{type:'array',minItems:1,items:{
          type:'object',additionalProperties:false,
          required:['effect_kind','selector_class','write_fields','permissions'],
          properties:{
            effect_kind:{enum:['create','update','upsert','delete','store']},
            selector_class:{enum:['none','id','match','ids','external_id','where','key']},
            write_fields:names,
            permissions:{type:'array',minItems:1,uniqueItems:true,items:name},
          },
        }},
        required_permissions:names,
        row_mapping:{type:'object',additionalProperties:valueSource},
        store_command:{type:'object',additionalProperties:false,
          required:['catalog_cid','command_ref','command_contract_cid'],
          properties:{catalog_cid:cid,
            command_ref:{type:'string',pattern:'^command:[A-Za-z0-9][A-Za-z0-9._/-]*\\.v[0-9]+$'},
            command_contract_cid:cid}},
        mapping_contract_cid:cid,
      },
      allOf:[{
        if:{properties:{primary_identity:{type:'null'}},required:['primary_identity']},
        then:{properties:{permission_rules:{items:{properties:{
          effect_kind:{const:'create'},selector_class:{const:'none'},
        }}}}},
      }],
    },
    semantics:{
      preimage:'entire_canonical_body_except_mapping_contract_cid',
      target_schema_identity:'canonical_cid_of_complete_target_schema_or_exact_external_schema_reference',
      permission_selection:'exactly_one_nonempty_rule_for_effect_kind_selector_class_and_exact_write_fields',
      row_mapping:'explicit_target_field_sources_no_implicit_same_name_copy',
      connector_manifest:'connector_manifest_cid_is_the_entry_cid_of_one_environment_manifest_entry_whose_connector_id_owns_target_ref',
      primary_identity:'required_nonnull_scalar_field_name_or_explicit_null_for_collection_only_create_without_selector_no_row_reference',
      collection_only:'resource_identity_cid_and_target_ref_bind_collection_not_row_identity_all_permission_rules_create_none_no_content_match_reconciliation',
      store_command:'optional_exact_original_mapping_catalog_command_relationship_not_authority_or_resource_reference_issuer',
      authority:'static_contract_not_current_resource_permission_or_apply_permit',
    },
    collection_resource_identity:{
      type:'object',additionalProperties:false,
      required:['version','provider_namespace','resource_kind','target_ref',
        'collection_identity','boundary_topology'],
      properties:{
        version:{const:'actql.collection_resource_identity/0.1'},
        provider_namespace:name,resource_kind:name,
        target_ref:{type:'string',pattern:'^connector://'},
        collection_identity:{type:'object',minProperties:1},
        boundary_topology:{const:'connector_connection'},
      },
    },
  };
  const legacy = mapping.schema;
  const permissions = legacy.properties.permission_rules;
  const rule = permissions.items;
  return {
    ...mapping,
    tuple_schema:{
      type:legacy.type,
      additionalProperties:legacy.additionalProperties,
      required:legacy.required,
      properties:{
        ...legacy.properties,
        schema:{const:'actql.mapping_contract/0.2'},
        primary_identity:{type:'object',additionalProperties:false,required:['kind','fields'],
          properties:{kind:{const:'tuple'},fields:{...names,minItems:2}}},
        permission_rules:{
          ...permissions,
          items:{
            ...rule,
            properties:{
              ...rule.properties,
              effect_kind:{enum:['update','delete','upsert']},
              selector_class:{enum:['match_tuple','key_tuple']},
            },
            if:{properties:{effect_kind:{const:'upsert'}}},
            then:{properties:{selector_class:{const:'key_tuple'}}},
            else:{properties:{selector_class:{const:'match_tuple'}}},
          },
        },
        store_command:false,
      },
    },
  };
}
