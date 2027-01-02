
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "public": {
          Tables: {
            "ai_call": {
                  Row: {
                    "cache_read_tokens": number | null,"cost_micro_usd": number | null,"created_at": string,"error_code": string | null,"est_micro_usd": number,"feature": string,"finished_at": string | null,"id": string,"input_tokens": number | null,"latency_ms": number | null,"model": string | null,"outcome": string | null,"output": Json | null,"output_tokens": number | null,"provider": string | null,"request": Json | null,"status": string,"subject_id": string | null,"tenant_id": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "cache_read_tokens"?: number | null,"cost_micro_usd"?: number | null,"created_at"?: string,"error_code"?: string | null,"est_micro_usd": number,"feature": string,"finished_at"?: string | null,"id"?: string,"input_tokens"?: number | null,"latency_ms"?: number | null,"model"?: string | null,"outcome"?: string | null,"output"?: Json | null,"output_tokens"?: number | null,"provider"?: string | null,"request"?: Json | null,"status"?: string,"subject_id"?: string | null,"tenant_id": string,"user_id": string
                  }
                  Update: {
                    "cache_read_tokens"?: number | null,"cost_micro_usd"?: number | null,"created_at"?: string,"error_code"?: string | null,"est_micro_usd"?: number,"feature"?: string,"finished_at"?: string | null,"id"?: string,"input_tokens"?: number | null,"latency_ms"?: number | null,"model"?: string | null,"outcome"?: string | null,"output"?: Json | null,"output_tokens"?: number | null,"provider"?: string | null,"request"?: Json | null,"status"?: string,"subject_id"?: string | null,"tenant_id"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ai_call_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ai_call_tenant_id_user_id_fkey"
      columns: ["tenant_id","user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    }
                  ]
                },"asset": {
                  Row: {
                    "category_id": string,"coverage_state": string,"coverage_state_until": string | null,"created_at": string,"created_by": string | null,"criticality": string | null,"custom_values": NonNullable<Json>,"deleted_at": string | null,"id": string,"in_service_date": string | null,"location_changed_at": string | null,"location_id": string | null,"location_reason": string | null,"manufacturer": string | null,"model": string | null,"name": string,"oem_vendor_id": string | null,"om_vendor_id": string | null,"parent_asset_id": string | null,"purchase_currency": string | null,"purchase_date": string | null,"purchase_value": number | null,"quantity": number,"serial_number": string | null,"status": string,"status_changed_at": string | null,"status_id": string,"status_reason": string | null,"tag": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "category_id": string,"coverage_state"?: string,"coverage_state_until"?: string | null,"created_at"?: string,"created_by"?: string | null,"criticality"?: string | null,"custom_values"?: NonNullable<Json>,"deleted_at"?: string | null,"id"?: string,"in_service_date"?: string | null,"location_changed_at"?: string | null,"location_id"?: string | null,"location_reason"?: string | null,"manufacturer"?: string | null,"model"?: string | null,"name": string,"oem_vendor_id"?: string | null,"om_vendor_id"?: string | null,"parent_asset_id"?: string | null,"purchase_currency"?: string | null,"purchase_date"?: string | null,"purchase_value"?: number | null,"quantity"?: number,"serial_number"?: string | null,"status"?: string,"status_changed_at"?: string | null,"status_id": string,"status_reason"?: string | null,"tag": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "category_id"?: string,"coverage_state"?: string,"coverage_state_until"?: string | null,"created_at"?: string,"created_by"?: string | null,"criticality"?: string | null,"custom_values"?: NonNullable<Json>,"deleted_at"?: string | null,"id"?: string,"in_service_date"?: string | null,"location_changed_at"?: string | null,"location_id"?: string | null,"location_reason"?: string | null,"manufacturer"?: string | null,"model"?: string | null,"name"?: string,"oem_vendor_id"?: string | null,"om_vendor_id"?: string | null,"parent_asset_id"?: string | null,"purchase_currency"?: string | null,"purchase_date"?: string | null,"purchase_value"?: number | null,"quantity"?: number,"serial_number"?: string | null,"status"?: string,"status_changed_at"?: string | null,"status_id"?: string,"status_reason"?: string | null,"tag"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_oem_vendor_fk"
      columns: ["tenant_id","oem_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_oem_vendor_fk"
      columns: ["tenant_id","oem_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_om_vendor_fk"
      columns: ["tenant_id","om_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_om_vendor_fk"
      columns: ["tenant_id","om_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_status_fk"
      columns: ["tenant_id","status_id","status"]
isOneToOne: false
      referencedRelation: "asset_status"
      referencedColumns: ["tenant_id","id","system_status"]
    },{
      foreignKeyName: "asset_tenant_id_category_id_fkey"
      columns: ["tenant_id","category_id"]
isOneToOne: false
      referencedRelation: "asset_category"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_tenant_id_location_id_fkey"
      columns: ["tenant_id","location_id"]
isOneToOne: false
      referencedRelation: "location"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_tenant_id_parent_asset_id_fkey"
      columns: ["tenant_id","parent_asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_tenant_id_parent_asset_id_fkey"
      columns: ["tenant_id","parent_asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_attachment": {
                  Row: {
                    "asset_id": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"file_name": string,"id": string,"mime_type": string,"object_path": string | null,"size_bytes": number,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"file_name": string,"id"?: string,"mime_type": string,"object_path"?: never,"size_bytes": number,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "asset_id"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"file_name"?: string,"id"?: string,"mime_type"?: string,"object_path"?: never,"size_bytes"?: number,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_attachment_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_attachment_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_attachment_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_attachment_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_attachment_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_category": {
                  Row: {
                    "code": string | null,"created_at": string,"created_by": string | null,"default_obligations": Json | null,"default_warranty_months": number | null,"deleted_at": string | null,"description": string | null,"id": string,"is_active": boolean,"name": string,"oem_vendor_ids": (string)[],"om_vendor_ids": (string)[],"parent_id": string | null,"status_ids": (string)[] | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "code"?: string | null,"created_at"?: string,"created_by"?: string | null,"default_obligations"?: Json | null,"default_warranty_months"?: number | null,"deleted_at"?: string | null,"description"?: string | null,"id"?: string,"is_active"?: boolean,"name": string,"oem_vendor_ids"?: (string)[],"om_vendor_ids"?: (string)[],"parent_id"?: string | null,"status_ids"?: (string)[] | null,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "code"?: string | null,"created_at"?: string,"created_by"?: string | null,"default_obligations"?: Json | null,"default_warranty_months"?: number | null,"deleted_at"?: string | null,"description"?: string | null,"id"?: string,"is_active"?: boolean,"name"?: string,"oem_vendor_ids"?: (string)[],"om_vendor_ids"?: (string)[],"parent_id"?: string | null,"status_ids"?: (string)[] | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_category_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_category_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_category_tenant_id_parent_id_fkey"
      columns: ["tenant_id","parent_id"]
isOneToOne: false
      referencedRelation: "asset_category"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_category_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"asset_status": {
                  Row: {
                    "code": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"is_active": boolean,"label": string,"system_status": string,"tenant_id": string,"tone": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"is_active"?: boolean,"label": string,"system_status": string,"tenant_id": string,"tone"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "code"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"is_active"?: boolean,"label"?: string,"system_status"?: string,"tenant_id"?: string,"tone"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "asset_status_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_status_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_status_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"assignment_group": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"is_active": boolean,"name": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"is_active"?: boolean,"name": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"is_active"?: boolean,"name"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "assignment_group_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignment_group_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignment_group_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"assignment_group_member": {
                  Row: {
                    "assignment_group_id": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"role": string,"tenant_id": string,"updated_at": string,"updated_by": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "assignment_group_id": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"role": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"user_id": string
                  }
                  Update: {
                    "assignment_group_id"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"role"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "assignment_group_member_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignment_group_member_tenant_id_assignment_group_id_fkey"
      columns: ["tenant_id","assignment_group_id"]
isOneToOne: false
      referencedRelation: "assignment_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "assignment_group_member_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignment_group_member_tenant_id_user_id_fkey"
      columns: ["tenant_id","user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "assignment_group_member_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"audit_log": {
                  Row: {
                    "action": string,"actor_type": string,"actor_user_id": string | null,"api_key_id": string | null,"category": string,"id": string,"new_data": Json | null,"occurred_at": string,"old_data": Json | null,"reason": string | null,"record_id": string,"table_name": string,"tenant_id": string,"transaction_id": number
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_type": string,"actor_user_id"?: string | null,"api_key_id"?: string | null,"category": string,"id"?: string,"new_data"?: Json | null,"occurred_at"?: string,"old_data"?: Json | null,"reason"?: string | null,"record_id": string,"table_name": string,"tenant_id": string,"transaction_id"?: number
                  }
                  Update: {
                    "action"?: string,"actor_type"?: string,"actor_user_id"?: string | null,"api_key_id"?: string | null,"category"?: string,"id"?: string,"new_data"?: Json | null,"occurred_at"?: string,"old_data"?: Json | null,"reason"?: string | null,"record_id"?: string,"table_name"?: string,"tenant_id"?: string,"transaction_id"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "audit_log_actor_user_id_fkey"
      columns: ["actor_user_id"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "audit_log_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    }
                  ]
                },"coverage": {
                  Row: {
                    "contract_currency": string | null,"contract_value": number | null,"coverage_type": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"end_date": string,"id": string,"notes": string | null,"reference": string | null,"renews_coverage_id": string | null,"start_date": string,"tenant_id": string,"updated_at": string,"updated_by": string | null,"vendor_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "contract_currency"?: string | null,"contract_value"?: number | null,"coverage_type": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"end_date": string,"id"?: string,"notes"?: string | null,"reference"?: string | null,"renews_coverage_id"?: string | null,"start_date": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"vendor_id": string
                  }
                  Update: {
                    "contract_currency"?: string | null,"contract_value"?: number | null,"coverage_type"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"end_date"?: string,"id"?: string,"notes"?: string | null,"reference"?: string | null,"renews_coverage_id"?: string | null,"start_date"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"vendor_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "coverage_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coverage_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coverage_tenant_id_renews_coverage_id_fkey"
      columns: ["tenant_id","renews_coverage_id"]
isOneToOne: false
      referencedRelation: "coverage"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_tenant_id_renews_coverage_id_fkey"
      columns: ["tenant_id","renews_coverage_id"]
isOneToOne: false
      referencedRelation: "coverage_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"coverage_asset": {
                  Row: {
                    "asset_id": string,"coverage_id": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"coverage_id": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "asset_id"?: string,"coverage_id"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "coverage_asset_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coverage_asset_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_asset_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_asset_tenant_id_coverage_id_fkey"
      columns: ["tenant_id","coverage_id"]
isOneToOne: false
      referencedRelation: "coverage"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_asset_tenant_id_coverage_id_fkey"
      columns: ["tenant_id","coverage_id"]
isOneToOne: false
      referencedRelation: "coverage_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_asset_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coverage_asset_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"domain_operation": {
                  Row: {
                    "code": string,"created_at": string,"id": string,"security_domain_id": string,"sort_order": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"created_at"?: string,"id"?: string,"security_domain_id": string,"sort_order"?: number,"updated_at"?: string
                  }
                  Update: {
                    "code"?: string,"created_at"?: string,"id"?: string,"security_domain_id"?: string,"sort_order"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "domain_operation_security_domain_id_fkey"
      columns: ["security_domain_id"]
isOneToOne: false
      referencedRelation: "security_domain"
      referencedColumns: ["id"]
    }
                  ]
                },"field_definition": {
                  Row: {
                    "category_id": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"entity": string,"id": string,"is_active": boolean,"is_required": boolean,"key": string,"label": string,"options": NonNullable<Json>,"pattern": string | null,"security_domain_id": string,"sort_order": number,"tenant_id": string,"type": string,"unit": string | null,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "category_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"entity": string,"id"?: string,"is_active"?: boolean,"is_required"?: boolean,"key": string,"label": string,"options"?: NonNullable<Json>,"pattern"?: string | null,"security_domain_id": string,"sort_order"?: number,"tenant_id": string,"type": string,"unit"?: string | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "category_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"entity"?: string,"id"?: string,"is_active"?: boolean,"is_required"?: boolean,"key"?: string,"label"?: string,"options"?: NonNullable<Json>,"pattern"?: string | null,"security_domain_id"?: string,"sort_order"?: number,"tenant_id"?: string,"type"?: string,"unit"?: string | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "field_definition_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "field_definition_security_domain_id_entity_fkey"
      columns: ["security_domain_id","entity"]
isOneToOne: false
      referencedRelation: "security_domain"
      referencedColumns: ["id","entity"]
    },{
      foreignKeyName: "field_definition_tenant_id_category_id_fkey"
      columns: ["tenant_id","category_id"]
isOneToOne: false
      referencedRelation: "asset_category"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "field_definition_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "field_definition_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"group_domain_policy": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"domain_operation_id": string,"id": string,"security_group_id": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"domain_operation_id": string,"id"?: string,"security_group_id": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"domain_operation_id"?: string,"id"?: string,"security_group_id"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "group_domain_policy_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "group_domain_policy_domain_operation_id_fkey"
      columns: ["domain_operation_id"]
isOneToOne: false
      referencedRelation: "domain_operation"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "group_domain_policy_tenant_id_security_group_id_fkey"
      columns: ["tenant_id","security_group_id"]
isOneToOne: false
      referencedRelation: "security_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "group_domain_policy_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"import_batch": {
                  Row: {
                    "columns": (string)[],"committed_at": string | null,"committed_by": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"expires_at": string,"file_name": string,"file_sha256": string,"file_size": number,"header_row": number,"id": string,"mapping": Json | null,"mapping_template_id": string | null,"outcome": Json | null,"row_count": number,"sheet_name": string,"sheet_names": (string)[],"status": string,"summary": Json | null,"tenant_id": string,"undone_at": string | null,"undone_by": string | null,"updated_at": string,"updated_by": string | null,"value_suggestions": Json | null,"warnings": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "columns": (string)[],"committed_at"?: string | null,"committed_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"expires_at"?: string,"file_name": string,"file_sha256": string,"file_size": number,"header_row": number,"id"?: string,"mapping"?: Json | null,"mapping_template_id"?: string | null,"outcome"?: Json | null,"row_count": number,"sheet_name": string,"sheet_names": (string)[],"status"?: string,"summary"?: Json | null,"tenant_id": string,"undone_at"?: string | null,"undone_by"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"value_suggestions"?: Json | null,"warnings"?: NonNullable<Json>
                  }
                  Update: {
                    "columns"?: (string)[],"committed_at"?: string | null,"committed_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"expires_at"?: string,"file_name"?: string,"file_sha256"?: string,"file_size"?: number,"header_row"?: number,"id"?: string,"mapping"?: Json | null,"mapping_template_id"?: string | null,"outcome"?: Json | null,"row_count"?: number,"sheet_name"?: string,"sheet_names"?: (string)[],"status"?: string,"summary"?: Json | null,"tenant_id"?: string,"undone_at"?: string | null,"undone_by"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"value_suggestions"?: Json | null,"warnings"?: NonNullable<Json>
                  }
                  Relationships: [
                    {
      foreignKeyName: "import_batch_committed_by_fkey"
      columns: ["committed_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "import_batch_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "import_batch_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "import_batch_tenant_id_mapping_template_id_fkey"
      columns: ["tenant_id","mapping_template_id"]
isOneToOne: false
      referencedRelation: "import_mapping_template"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "import_batch_undone_by_fkey"
      columns: ["undone_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "import_batch_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"import_mapping_template": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"headers": (string)[],"id": string,"name": string,"targets": NonNullable<Json>,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"headers": (string)[],"id"?: string,"name": string,"targets": NonNullable<Json>,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"headers"?: (string)[],"id"?: string,"name"?: string,"targets"?: NonNullable<Json>,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "import_mapping_template_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "import_mapping_template_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "import_mapping_template_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"import_row": {
                  Row: {
                    "batch_id": string,"cells": NonNullable<Json>,"created_at": string,"id": string,"messages": Json | null,"payload": Json | null,"result": string | null,"row_number": number,"tenant_id": string,"undo_blocked": string | null,"undone_at": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "batch_id": string,"cells": NonNullable<Json>,"created_at"?: string,"id"?: string,"messages"?: Json | null,"payload"?: Json | null,"result"?: string | null,"row_number": number,"tenant_id": string,"undo_blocked"?: string | null,"undone_at"?: string | null
                  }
                  Update: {
                    "batch_id"?: string,"cells"?: NonNullable<Json>,"created_at"?: string,"id"?: string,"messages"?: Json | null,"payload"?: Json | null,"result"?: string | null,"row_number"?: number,"tenant_id"?: string,"undo_blocked"?: string | null,"undone_at"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "import_row_tenant_id_batch_id_fkey"
      columns: ["tenant_id","batch_id"]
isOneToOne: false
      referencedRelation: "import_batch"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "import_row_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    }
                  ]
                },"insight_widget": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"name": string,"query": NonNullable<Json>,"shared": boolean,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"name": string,"query": NonNullable<Json>,"shared"?: boolean,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"name"?: string,"query"?: NonNullable<Json>,"shared"?: boolean,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "insight_widget_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "insight_widget_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "insight_widget_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"location": {
                  Row: {
                    "active": boolean,"code": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"location_type": string | null,"name": string,"parent_id": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"code"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"location_type"?: string | null,"name": string,"parent_id"?: string | null,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "active"?: boolean,"code"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"location_type"?: string | null,"name"?: string,"parent_id"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "location_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "location_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "location_tenant_id_parent_id_fkey"
      columns: ["tenant_id","parent_id"]
isOneToOne: false
      referencedRelation: "location"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "location_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"notification": {
                  Row: {
                    "asset_id": string,"created_at": string,"domain": string,"emailed_on": string | null,"event_id": string,"event_type": string,"id": string,"payload": NonNullable<Json>,"read_at": string | null,"tenant_id": string,"ticket_email_id": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"created_at"?: string,"domain": string,"emailed_on"?: string | null,"event_id": string,"event_type": string,"id"?: string,"payload": NonNullable<Json>,"read_at"?: string | null,"tenant_id": string,"ticket_email_id"?: string | null,"user_id": string
                  }
                  Update: {
                    "asset_id"?: string,"created_at"?: string,"domain"?: string,"emailed_on"?: string | null,"event_id"?: string,"event_type"?: string,"id"?: string,"payload"?: NonNullable<Json>,"read_at"?: string | null,"tenant_id"?: string,"ticket_email_id"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notification_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "notification_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "notification_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "notification_tenant_id_user_id_fkey"
      columns: ["tenant_id","user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    }
                  ]
                },"obligation": {
                  Row: {
                    "anchor": string,"asset_id": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"due_state": string,"due_state_until": string | null,"first_due_date": string,"id": string,"interval_count": number,"interval_unit": string,"is_active": boolean,"last_done_date": string | null,"name": string,"next_due_date": string,"notes": string | null,"obligation_type": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "anchor": string,"asset_id": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"due_state"?: string,"due_state_until"?: string | null,"first_due_date": string,"id"?: string,"interval_count": number,"interval_unit": string,"is_active"?: boolean,"last_done_date"?: string | null,"name": string,"next_due_date": string,"notes"?: string | null,"obligation_type": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "anchor"?: string,"asset_id"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"due_state"?: string,"due_state_until"?: string | null,"first_due_date"?: string,"id"?: string,"interval_count"?: number,"interval_unit"?: string,"is_active"?: boolean,"last_done_date"?: string | null,"name"?: string,"next_due_date"?: string,"notes"?: string | null,"obligation_type"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "obligation_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "obligation_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "obligation_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "obligation_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "obligation_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"policy_change_set": {
                  Row: {
                    "activated_at": string | null,"activated_by": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"status": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "activated_at"?: string | null,"activated_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"status"?: string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "activated_at"?: string | null,"activated_by"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"status"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "policy_change_set_activated_by_fkey"
      columns: ["activated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "policy_change_set_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "policy_change_set_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "policy_change_set_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"policy_change_set_item": {
                  Row: {
                    "before_ids": (string)[] | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"operation_ids": (string)[],"policy_change_set_id": string,"security_group_id": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "before_ids"?: (string)[] | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"operation_ids": (string)[],"policy_change_set_id": string,"security_group_id": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "before_ids"?: (string)[] | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"operation_ids"?: (string)[],"policy_change_set_id"?: string,"security_group_id"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "policy_change_set_item_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "policy_change_set_item_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "policy_change_set_item_tenant_id_policy_change_set_id_fkey"
      columns: ["tenant_id","policy_change_set_id"]
isOneToOne: false
      referencedRelation: "policy_change_set"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "policy_change_set_item_tenant_id_security_group_id_fkey"
      columns: ["tenant_id","security_group_id"]
isOneToOne: false
      referencedRelation: "security_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "policy_change_set_item_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"rls_sample": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"name": string,"parent_id": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"name": string,"parent_id"?: string | null,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"name"?: string,"parent_id"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "rls_sample_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rls_sample_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rls_sample_tenant_id_parent_id_fkey"
      columns: ["tenant_id","parent_id"]
isOneToOne: false
      referencedRelation: "rls_sample"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "rls_sample_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"saved_view": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"entity": string,"filters": NonNullable<Json>,"id": string,"name": string,"sort": string,"tenant_id": string,"updated_at": string,"updated_by": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"entity": string,"filters"?: NonNullable<Json>,"id"?: string,"name": string,"sort"?: string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"user_id"?: string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"entity"?: string,"filters"?: NonNullable<Json>,"id"?: string,"name"?: string,"sort"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "saved_view_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "saved_view_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "saved_view_tenant_id_user_id_fkey"
      columns: ["tenant_id","user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "saved_view_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "saved_view_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"scope_profile": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"id": string,"name": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"name": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"id"?: string,"name"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "scope_profile_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scope_profile_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scope_profile_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"scope_profile_rule": {
                  Row: {
                    "category_id": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"dimension": string,"id": string,"location_id": string | null,"scope_profile_id": string,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "category_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"dimension": string,"id"?: string,"location_id"?: string | null,"scope_profile_id": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "category_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"dimension"?: string,"id"?: string,"location_id"?: string | null,"scope_profile_id"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "scope_profile_rule_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scope_profile_rule_tenant_id_category_id_fkey"
      columns: ["tenant_id","category_id"]
isOneToOne: false
      referencedRelation: "asset_category"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "scope_profile_rule_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "scope_profile_rule_tenant_id_location_id_fkey"
      columns: ["tenant_id","location_id"]
isOneToOne: false
      referencedRelation: "location"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "scope_profile_rule_tenant_id_scope_profile_id_fkey"
      columns: ["tenant_id","scope_profile_id"]
isOneToOne: false
      referencedRelation: "scope_profile"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "scope_profile_rule_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"security_domain": {
                  Row: {
                    "code": string,"created_at": string,"description": string,"entity": string,"id": string,"is_system": boolean,"kind": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"created_at"?: string,"description": string,"entity": string,"id"?: string,"is_system"?: boolean,"kind": string,"updated_at"?: string
                  }
                  Update: {
                    "code"?: string,"created_at"?: string,"description"?: string,"entity"?: string,"id"?: string,"is_system"?: boolean,"kind"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"security_group": {
                  Row: {
                    "code": string,"created_at": string,"created_by": string | null,"deleted_at": string | null,"description": string | null,"group_type": string,"id": string,"name": string,"template_code": string | null,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"description"?: string | null,"group_type"?: string,"id"?: string,"name": string,"template_code"?: string | null,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "code"?: string,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"description"?: string | null,"group_type"?: string,"id"?: string,"name"?: string,"template_code"?: string | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "security_group_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "security_group_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "security_group_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"service_record": {
                  Row: {
                    "advanced": boolean,"asset_id": string,"certificate_expiry": string | null,"cost_amount": number | null,"cost_currency": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"done_by_user_id": string | null,"done_on": string,"id": string,"notes": string | null,"obligation_id": string | null,"outcome": string | null,"prev_last_done_date": string | null,"prev_next_due_date": string | null,"prev_rule": Json | null,"tenant_id": string,"ticket_id": string | null,"updated_at": string,"updated_by": string | null,"vendor_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "advanced": boolean,"asset_id": string,"certificate_expiry"?: string | null,"cost_amount"?: number | null,"cost_currency"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"done_by_user_id"?: string | null,"done_on": string,"id"?: string,"notes"?: string | null,"obligation_id"?: string | null,"outcome"?: string | null,"prev_last_done_date"?: string | null,"prev_next_due_date"?: string | null,"prev_rule"?: Json | null,"tenant_id": string,"ticket_id"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"vendor_id"?: string | null
                  }
                  Update: {
                    "advanced"?: boolean,"asset_id"?: string,"certificate_expiry"?: string | null,"cost_amount"?: number | null,"cost_currency"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"done_by_user_id"?: string | null,"done_on"?: string,"id"?: string,"notes"?: string | null,"obligation_id"?: string | null,"outcome"?: string | null,"prev_last_done_date"?: string | null,"prev_next_due_date"?: string | null,"prev_rule"?: Json | null,"tenant_id"?: string,"ticket_id"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"vendor_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "service_record_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_done_by_user_id_fkey"
      columns: ["done_by_user_id"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_tenant_id_obligation_id_fkey"
      columns: ["tenant_id","obligation_id"]
isOneToOne: false
      referencedRelation: "obligation"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_ticket_fkey"
      columns: ["tenant_id","ticket_id"]
isOneToOne: false
      referencedRelation: "ticket"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"service_record_attachment": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"file_name": string,"id": string,"mime_type": string,"object_path": string | null,"service_record_id": string,"size_bytes": number,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"file_name": string,"id"?: string,"mime_type": string,"object_path"?: never,"service_record_id": string,"size_bytes": number,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"file_name"?: string,"id"?: string,"mime_type"?: string,"object_path"?: never,"service_record_id"?: string,"size_bytes"?: number,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "service_record_attachment_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_attachment_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_attachment_tenant_id_service_record_id_fkey"
      columns: ["tenant_id","service_record_id"]
isOneToOne: false
      referencedRelation: "service_record"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_attachment_tenant_id_service_record_id_fkey"
      columns: ["tenant_id","service_record_id"]
isOneToOne: false
      referencedRelation: "service_record_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_attachment_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"tenant": {
                  Row: {
                    "asset_tag_pattern": string,"coverage_expiring_days": number,"coverage_refresh_after": string | null,"created_at": string,"created_by": string | null,"currency_code": string,"date_format": string,"deleted_at": string | null,"fiscal_year_start_month": number,"id": string,"locale": string,"name": string,"obligation_due_soon_days": number,"obligation_refresh_after": string | null,"required_asset_fields": (string)[],"slug": string,"status": string,"time_zone": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_tag_pattern"?: string,"coverage_expiring_days"?: number,"coverage_refresh_after"?: string | null,"created_at"?: string,"created_by"?: string | null,"currency_code": string,"date_format": string,"deleted_at"?: string | null,"fiscal_year_start_month": number,"id"?: string,"locale": string,"name": string,"obligation_due_soon_days"?: number,"obligation_refresh_after"?: string | null,"required_asset_fields"?: (string)[],"slug": string,"status"?: string,"time_zone": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "asset_tag_pattern"?: string,"coverage_expiring_days"?: number,"coverage_refresh_after"?: string | null,"created_at"?: string,"created_by"?: string | null,"currency_code"?: string,"date_format"?: string,"deleted_at"?: string | null,"fiscal_year_start_month"?: number,"id"?: string,"locale"?: string,"name"?: string,"obligation_due_soon_days"?: number,"obligation_refresh_after"?: string | null,"required_asset_fields"?: (string)[],"slug"?: string,"status"?: string,"time_zone"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "tenant_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "tenant_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"tenant_entitlement": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"feature_code": string,"id": string,"limit_value": number | null,"tenant_id": string,"updated_at": string,"updated_by": string | null,"valid_from": string,"valid_to": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"feature_code": string,"id"?: string,"limit_value"?: number | null,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"valid_from"?: string,"valid_to"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"feature_code"?: string,"id"?: string,"limit_value"?: number | null,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"valid_from"?: string,"valid_to"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "tenant_entitlement_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "tenant_entitlement_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "tenant_entitlement_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"tenant_membership": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"email_digest": boolean,"id": string,"permission_version": number,"status": string,"tenant_id": string,"updated_at": string,"updated_by": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"email_digest"?: boolean,"id"?: string,"permission_version"?: number,"status"?: string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"email_digest"?: boolean,"id"?: string,"permission_version"?: number,"status"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "tenant_membership_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "tenant_membership_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "tenant_membership_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "tenant_membership_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"ticket": {
                  Row: {
                    "asset_id": string,"assignee_user_id": string | null,"assignment_group_id": string | null,"backup_at": string | null,"cancelled_by_user_id": string | null,"created_at": string,"created_by": string | null,"deleted_at": string | null,"details": string | null,"finished_at": string | null,"fix_by": string | null,"fix_hours": number | null,"fix_missed_at": string | null,"held_at": string | null,"id": string,"obligation_due_date": string | null,"obligation_id": string | null,"priority": string,"reported_by_user_id": string | null,"respond_by": string | null,"respond_missed_at": string | null,"responded_at": string | null,"started_at": string | null,"status": string,"tenant_id": string,"ticket_no": number,"ticket_type": string,"title": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "asset_id": string,"assignee_user_id"?: string | null,"assignment_group_id"?: string | null,"backup_at"?: string | null,"cancelled_by_user_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"details"?: string | null,"finished_at"?: string | null,"fix_by"?: string | null,"fix_hours"?: number | null,"fix_missed_at"?: string | null,"held_at"?: string | null,"id"?: string,"obligation_due_date"?: string | null,"obligation_id"?: string | null,"priority": string,"reported_by_user_id"?: string | null,"respond_by"?: string | null,"respond_missed_at"?: string | null,"responded_at"?: string | null,"started_at"?: string | null,"status"?: string,"tenant_id": string,"ticket_no": number,"ticket_type": string,"title": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "asset_id"?: string,"assignee_user_id"?: string | null,"assignment_group_id"?: string | null,"backup_at"?: string | null,"cancelled_by_user_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"details"?: string | null,"finished_at"?: string | null,"fix_by"?: string | null,"fix_hours"?: number | null,"fix_missed_at"?: string | null,"held_at"?: string | null,"id"?: string,"obligation_due_date"?: string | null,"obligation_id"?: string | null,"priority"?: string,"reported_by_user_id"?: string | null,"respond_by"?: string | null,"respond_missed_at"?: string | null,"responded_at"?: string | null,"started_at"?: string | null,"status"?: string,"tenant_id"?: string,"ticket_no"?: number,"ticket_type"?: string,"title"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "ticket_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_tenant_id_assignee_user_id_fkey"
      columns: ["tenant_id","assignee_user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "ticket_tenant_id_assignment_group_id_fkey"
      columns: ["tenant_id","assignment_group_id"]
isOneToOne: false
      referencedRelation: "assignment_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_tenant_id_cancelled_by_user_id_fkey"
      columns: ["tenant_id","cancelled_by_user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "ticket_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_tenant_id_obligation_id_fkey"
      columns: ["tenant_id","obligation_id"]
isOneToOne: false
      referencedRelation: "obligation"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_tenant_id_reported_by_user_id_fkey"
      columns: ["tenant_id","reported_by_user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "ticket_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"ticket_attachment": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"file_name": string,"id": string,"mime_type": string,"object_path": string | null,"size_bytes": number,"tenant_id": string,"ticket_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"file_name": string,"id"?: string,"mime_type": string,"object_path"?: never,"size_bytes": number,"tenant_id": string,"ticket_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"file_name"?: string,"id"?: string,"mime_type"?: string,"object_path"?: never,"size_bytes"?: number,"tenant_id"?: string,"ticket_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "ticket_attachment_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_attachment_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_attachment_tenant_id_ticket_id_fkey"
      columns: ["tenant_id","ticket_id"]
isOneToOne: false
      referencedRelation: "ticket"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_attachment_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"ticket_event": {
                  Row: {
                    "actor_user_id": string | null,"asset_id": string,"created_at": string,"data": NonNullable<Json>,"id": string,"kind": string,"note": string | null,"tenant_id": string,"ticket_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "actor_user_id"?: string | null,"asset_id": string,"created_at"?: string,"data"?: NonNullable<Json>,"id"?: string,"kind": string,"note"?: string | null,"tenant_id": string,"ticket_id": string
                  }
                  Update: {
                    "actor_user_id"?: string | null,"asset_id"?: string,"created_at"?: string,"data"?: NonNullable<Json>,"id"?: string,"kind"?: string,"note"?: string | null,"tenant_id"?: string,"ticket_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "ticket_event_tenant_id_actor_user_id_fkey"
      columns: ["tenant_id","actor_user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "ticket_event_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_event_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_event_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_event_tenant_id_ticket_id_fkey"
      columns: ["tenant_id","ticket_id"]
isOneToOne: false
      referencedRelation: "ticket"
      referencedColumns: ["tenant_id","id"]
    }
                  ]
                },"ticket_rule": {
                  Row: {
                    "assignment_group_id": string,"category_id": string | null,"created_at": string,"created_by": string | null,"criticality": string | null,"deleted_at": string | null,"id": string,"is_active": boolean,"lead_days": number | null,"location_id": string | null,"obligation_type": string | null,"sort_order": number,"tenant_id": string,"ticket_type": string | null,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "assignment_group_id": string,"category_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"criticality"?: string | null,"deleted_at"?: string | null,"id"?: string,"is_active"?: boolean,"lead_days"?: number | null,"location_id"?: string | null,"obligation_type"?: string | null,"sort_order": number,"tenant_id": string,"ticket_type"?: string | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "assignment_group_id"?: string,"category_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"criticality"?: string | null,"deleted_at"?: string | null,"id"?: string,"is_active"?: boolean,"lead_days"?: number | null,"location_id"?: string | null,"obligation_type"?: string | null,"sort_order"?: number,"tenant_id"?: string,"ticket_type"?: string | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "ticket_rule_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_rule_tenant_id_assignment_group_id_fkey"
      columns: ["tenant_id","assignment_group_id"]
isOneToOne: false
      referencedRelation: "assignment_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_rule_tenant_id_category_id_fkey"
      columns: ["tenant_id","category_id"]
isOneToOne: false
      referencedRelation: "asset_category"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_rule_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_rule_tenant_id_location_id_fkey"
      columns: ["tenant_id","location_id"]
isOneToOne: false
      referencedRelation: "location"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_rule_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"ticket_setting": {
                  Row: {
                    "auto_create_from": string | null,"created_at": string,"created_by": string | null,"default_group_id": string | null,"default_lead_days": number,"deleted_at": string | null,"fix_high_hours": number,"fix_low_hours": number,"fix_medium_hours": number,"id": string,"respond_breakdown_hours": number,"respond_planned_hours": number,"respond_request_hours": number,"tenant_id": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "auto_create_from"?: string | null,"created_at"?: string,"created_by"?: string | null,"default_group_id"?: string | null,"default_lead_days"?: number,"deleted_at"?: string | null,"fix_high_hours"?: number,"fix_low_hours"?: number,"fix_medium_hours"?: number,"id"?: string,"respond_breakdown_hours"?: number,"respond_planned_hours"?: number,"respond_request_hours"?: number,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "auto_create_from"?: string | null,"created_at"?: string,"created_by"?: string | null,"default_group_id"?: string | null,"default_lead_days"?: number,"deleted_at"?: string | null,"fix_high_hours"?: number,"fix_low_hours"?: number,"fix_medium_hours"?: number,"id"?: string,"respond_breakdown_hours"?: number,"respond_planned_hours"?: number,"respond_request_hours"?: number,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "ticket_setting_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_setting_tenant_id_default_group_id_fkey"
      columns: ["tenant_id","default_group_id"]
isOneToOne: false
      referencedRelation: "assignment_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "ticket_setting_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: true
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "ticket_setting_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"user_group_assignment": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"effective_from": string,"effective_to": string | null,"id": string,"scope_profile_id": string | null,"security_group_id": string,"tenant_id": string,"updated_at": string,"updated_by": string | null,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"effective_from"?: string,"effective_to"?: string | null,"id"?: string,"scope_profile_id"?: string | null,"security_group_id": string,"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"effective_from"?: string,"effective_to"?: string | null,"id"?: string,"scope_profile_id"?: string | null,"security_group_id"?: string,"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "user_group_assignment_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "user_group_assignment_tenant_id_scope_profile_id_fkey"
      columns: ["tenant_id","scope_profile_id"]
isOneToOne: false
      referencedRelation: "scope_profile"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "user_group_assignment_tenant_id_security_group_id_fkey"
      columns: ["tenant_id","security_group_id"]
isOneToOne: false
      referencedRelation: "security_group"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "user_group_assignment_tenant_id_user_id_fkey"
      columns: ["tenant_id","user_id"]
isOneToOne: false
      referencedRelation: "tenant_membership"
      referencedColumns: ["tenant_id","user_id"]
    },{
      foreignKeyName: "user_group_assignment_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "user_group_assignment_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"user_profile": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"display_name": string,"email": string,"id": string,"kind": string,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"display_name": string,"email": string,"id": string,"kind"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"display_name"?: string,"email"?: string,"id"?: string,"kind"?: string,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "user_profile_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "user_profile_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"vendor": {
                  Row: {
                    "address": string | null,"code": string | null,"created_at": string,"created_by": string | null,"custom_values": NonNullable<Json>,"deleted_at": string | null,"email": string | null,"id": string,"is_active": boolean,"name": string,"notes": string | null,"phone": string | null,"roles": (string)[],"tenant_id": string,"updated_at": string,"updated_by": string | null,"website": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "address"?: string | null,"code"?: string | null,"created_at"?: string,"created_by"?: string | null,"custom_values"?: NonNullable<Json>,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"is_active"?: boolean,"name": string,"notes"?: string | null,"phone"?: string | null,"roles"?: (string)[],"tenant_id": string,"updated_at"?: string,"updated_by"?: string | null,"website"?: string | null
                  }
                  Update: {
                    "address"?: string | null,"code"?: string | null,"created_at"?: string,"created_by"?: string | null,"custom_values"?: NonNullable<Json>,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"is_active"?: boolean,"name"?: string,"notes"?: string | null,"phone"?: string | null,"roles"?: (string)[],"tenant_id"?: string,"updated_at"?: string,"updated_by"?: string | null,"website"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "vendor_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendor_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendor_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"vendor_contact": {
                  Row: {
                    "created_at": string,"created_by": string | null,"deleted_at": string | null,"email": string | null,"id": string,"is_primary": boolean,"name": string,"phone": string | null,"tenant_id": string,"title": string | null,"updated_at": string,"updated_by": string | null,"vendor_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"is_primary"?: boolean,"name": string,"phone"?: string | null,"tenant_id": string,"title"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"vendor_id": string
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"deleted_at"?: string | null,"email"?: string | null,"id"?: string,"is_primary"?: boolean,"name"?: string,"phone"?: string | null,"tenant_id"?: string,"title"?: string | null,"updated_at"?: string,"updated_by"?: string | null,"vendor_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "vendor_contact_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendor_contact_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendor_contact_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "vendor_contact_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "vendor_contact_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            "asset_view": {
                  Row: {
                    "category_id": string | null,"coverage_state": string | null,"created_at": string | null,"created_by": string | null,"criticality": string | null,"custom_values": Json | null,"id": string | null,"in_service_date": string | null,"location_changed_at": string | null,"location_id": string | null,"location_reason": string | null,"manufacturer": string | null,"model": string | null,"name": string | null,"oem_vendor_id": string | null,"om_vendor_id": string | null,"parent_asset_id": string | null,"purchase_currency": string | null,"purchase_date": string | null,"purchase_value": number | null,"quantity": number | null,"serial_number": string | null,"status": string | null,"status_changed_at": string | null,"status_id": string | null,"status_reason": string | null,"tag": string | null,"tenant_id": string | null,"updated_at": string | null,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "category_id"?: string | null,"coverage_state"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"criticality"?: string | null,"custom_values"?: never,"id"?: string | null,"in_service_date"?: string | null,"location_changed_at"?: string | null,"location_id"?: string | null,"location_reason"?: string | null,"manufacturer"?: string | null,"model"?: string | null,"name"?: string | null,"oem_vendor_id"?: string | null,"om_vendor_id"?: string | null,"parent_asset_id"?: string | null,"purchase_currency"?: never,"purchase_date"?: string | null,"purchase_value"?: never,"quantity"?: number | null,"serial_number"?: string | null,"status"?: string | null,"status_changed_at"?: string | null,"status_id"?: string | null,"status_reason"?: string | null,"tag"?: string | null,"tenant_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null
                         }
                        Update: {
                           "category_id"?: string | null,"coverage_state"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"criticality"?: string | null,"custom_values"?: never,"id"?: string | null,"in_service_date"?: string | null,"location_changed_at"?: string | null,"location_id"?: string | null,"location_reason"?: string | null,"manufacturer"?: string | null,"model"?: string | null,"name"?: string | null,"oem_vendor_id"?: string | null,"om_vendor_id"?: string | null,"parent_asset_id"?: string | null,"purchase_currency"?: never,"purchase_date"?: string | null,"purchase_value"?: never,"quantity"?: number | null,"serial_number"?: string | null,"status"?: string | null,"status_changed_at"?: string | null,"status_id"?: string | null,"status_reason"?: string | null,"tag"?: string | null,"tenant_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "asset_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_oem_vendor_fk"
      columns: ["tenant_id","oem_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_oem_vendor_fk"
      columns: ["tenant_id","oem_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_om_vendor_fk"
      columns: ["tenant_id","om_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_om_vendor_fk"
      columns: ["tenant_id","om_vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_status_fk"
      columns: ["tenant_id","status_id","status"]
isOneToOne: false
      referencedRelation: "asset_status"
      referencedColumns: ["tenant_id","id","system_status"]
    },{
      foreignKeyName: "asset_tenant_id_category_id_fkey"
      columns: ["tenant_id","category_id"]
isOneToOne: false
      referencedRelation: "asset_category"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "asset_tenant_id_location_id_fkey"
      columns: ["tenant_id","location_id"]
isOneToOne: false
      referencedRelation: "location"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_tenant_id_parent_asset_id_fkey"
      columns: ["tenant_id","parent_asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_tenant_id_parent_asset_id_fkey"
      columns: ["tenant_id","parent_asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "asset_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"coverage_view": {
                  Row: {
                    "contract_currency": string | null,"contract_value": number | null,"coverage_type": string | null,"created_at": string | null,"created_by": string | null,"end_date": string | null,"id": string | null,"notes": string | null,"reference": string | null,"renews_coverage_id": string | null,"start_date": string | null,"status": string | null,"tenant_id": string | null,"updated_at": string | null,"updated_by": string | null,"vendor_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "contract_currency"?: never,"contract_value"?: never,"coverage_type"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"end_date"?: string | null,"id"?: string | null,"notes"?: string | null,"reference"?: string | null,"renews_coverage_id"?: string | null,"start_date"?: string | null,"status"?: never,"tenant_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null,"vendor_id"?: string | null
                         }
                        Update: {
                           "contract_currency"?: never,"contract_value"?: never,"coverage_type"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"end_date"?: string | null,"id"?: string | null,"notes"?: string | null,"reference"?: string | null,"renews_coverage_id"?: string | null,"start_date"?: string | null,"status"?: never,"tenant_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null,"vendor_id"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "coverage_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coverage_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "coverage_tenant_id_renews_coverage_id_fkey"
      columns: ["tenant_id","renews_coverage_id"]
isOneToOne: false
      referencedRelation: "coverage"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_tenant_id_renews_coverage_id_fkey"
      columns: ["tenant_id","renews_coverage_id"]
isOneToOne: false
      referencedRelation: "coverage_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "coverage_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"my_permission": {
                  Row: {
                    "domain": string | null,"operation": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"service_record_view": {
                  Row: {
                    "advanced": boolean | null,"asset_id": string | null,"certificate_expiry": string | null,"cost_amount": number | null,"cost_currency": string | null,"created_at": string | null,"created_by": string | null,"done_by_user_id": string | null,"done_on": string | null,"id": string | null,"notes": string | null,"obligation_id": string | null,"outcome": string | null,"tenant_id": string | null,"ticket_id": string | null,"updated_at": string | null,"updated_by": string | null,"vendor_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "advanced"?: boolean | null,"asset_id"?: string | null,"certificate_expiry"?: string | null,"cost_amount"?: never,"cost_currency"?: never,"created_at"?: string | null,"created_by"?: string | null,"done_by_user_id"?: string | null,"done_on"?: string | null,"id"?: string | null,"notes"?: string | null,"obligation_id"?: string | null,"outcome"?: string | null,"tenant_id"?: string | null,"ticket_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null,"vendor_id"?: string | null
                         }
                        Update: {
                           "advanced"?: boolean | null,"asset_id"?: string | null,"certificate_expiry"?: string | null,"cost_amount"?: never,"cost_currency"?: never,"created_at"?: string | null,"created_by"?: string | null,"done_by_user_id"?: string | null,"done_on"?: string | null,"id"?: string | null,"notes"?: string | null,"obligation_id"?: string | null,"outcome"?: string | null,"tenant_id"?: string | null,"ticket_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null,"vendor_id"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "service_record_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_done_by_user_id_fkey"
      columns: ["done_by_user_id"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_asset_id_fkey"
      columns: ["tenant_id","asset_id"]
isOneToOne: false
      referencedRelation: "asset_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "service_record_tenant_id_obligation_id_fkey"
      columns: ["tenant_id","obligation_id"]
isOneToOne: false
      referencedRelation: "obligation"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_tenant_id_vendor_id_fkey"
      columns: ["tenant_id","vendor_id"]
isOneToOne: false
      referencedRelation: "vendor_view"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_ticket_fkey"
      columns: ["tenant_id","ticket_id"]
isOneToOne: false
      referencedRelation: "ticket"
      referencedColumns: ["tenant_id","id"]
    },{
      foreignKeyName: "service_record_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                },"vendor_view": {
                  Row: {
                    "address": string | null,"code": string | null,"created_at": string | null,"created_by": string | null,"custom_values": Json | null,"email": string | null,"id": string | null,"is_active": boolean | null,"name": string | null,"notes": string | null,"phone": string | null,"roles": (string)[] | null,"tenant_id": string | null,"updated_at": string | null,"updated_by": string | null,"website": string | null
                  }
                  ComputedFields: never
                  Insert: {
                           "address"?: string | null,"code"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"custom_values"?: never,"email"?: string | null,"id"?: string | null,"is_active"?: boolean | null,"name"?: string | null,"notes"?: string | null,"phone"?: string | null,"roles"?: (string)[] | null,"tenant_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null,"website"?: string | null
                         }
                        Update: {
                           "address"?: string | null,"code"?: string | null,"created_at"?: string | null,"created_by"?: string | null,"custom_values"?: never,"email"?: string | null,"id"?: string | null,"is_active"?: boolean | null,"name"?: string | null,"notes"?: string | null,"phone"?: string | null,"roles"?: (string)[] | null,"tenant_id"?: string | null,"updated_at"?: string | null,"updated_by"?: string | null,"website"?: string | null
                         }
                        Relationships: [
                    {
      foreignKeyName: "vendor_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendor_tenant_id_fkey"
      columns: ["tenant_id"]
isOneToOne: false
      referencedRelation: "tenant"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "vendor_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "user_profile"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Functions: {
            "activate_change_set":
{ Args: { "p_change_set_id": string }; Returns: undefined
                           },
"ai_usage":
{ Args: Record<PropertyKey, never>; Returns: Json
                           },
"allowed_asset_statuses":
{ Args: { "p_asset_id": string }; Returns: string[]
                           },
"api_keys":
{ Args: Record<PropertyKey, never>; Returns: {
              "created_at": string,"expires_at": string,"id": string,"last_used_at": string,"name": string,"prefix": string,"revoked_at": string,"user_id": string
            }[]
                           },
"asset_attachments":
{ Args: { "p_asset_id": string }; Returns: {
              "created_at": string,"file_name": string,"id": string,"mime_type": string,"size_bytes": number,"uploaded_by": string
            }[]
                           },
"asset_coverage":
{ Args: { "p_asset_ids": (string)[] }; Returns: {
              "asset_id": string,"coverage_group": string,"coverage_id": string,"end_date": string,"start_date": string,"status": string,"vendor_id": string
            }[]
                           },
"asset_history":
{ Args: { "p_asset_id": string,"p_before"?: string,"p_before_id"?: string,"p_limit"?: number }; Returns: {
              "action": string,"actor_name": string,"actor_type": string,"hidden_fields": (string)[],"id": string,"new_data": Json,"occurred_at": string,"old_data": Json
            }[]
                           },
"assign_ticket":
{ Args: { "p_ticket_id": string,"p_user_id": string }; Returns: undefined
                           },
"assignment_group_people":
{ Args: Record<PropertyKey, never>; Returns: {
              "assignment_group_id": string,"display_name": string,"role": string,"user_id": string
            }[]
                           },
"cancel_ticket":
{ Args: { "p_reason": string,"p_ticket_id": string }; Returns: undefined
                           },
"category_defaults":
{ Args: { "p_category_id": string }; Returns: {
              "default_obligations": Json,"default_warranty_months": number,"obligations_from": string,"warranty_from": string
            }[]
                           },
"category_statuses":
{ Args: { "p_category_id"?: string }; Returns: (string)[]
                           },
"category_vendors":
{ Args: { "p_category_id": string,"p_role": string }; Returns: string[]
                           },
"change_asset_status":
{ Args: { "p_asset_id": string,"p_reason"?: string,"p_status": string }; Returns: undefined
                           } |
{ Args: { "p_asset_id": string,"p_reason"?: string,"p_status_id": string }; Returns: undefined
                           },
"change_set_diff":
{ Args: { "p_change_set_id": string }; Returns: {
              "change": string,"domain_code": string,"group_name": string,"operation_code": string,"security_group_id": string
            }[]
                           },
"comment_ticket":
{ Args: { "p_comment": string,"p_ticket_id": string }; Returns: undefined
                           },
"complete_obligation":
{ Args: { "p_certificate_expiry"?: string,"p_cost"?: number,"p_currency"?: string,"p_done_by"?: string,"p_done_on": string,"p_expected_due"?: string,"p_notes"?: string,"p_obligation_id": string,"p_outcome"?: string,"p_vendor_id"?: string }; Returns: string
                           },
"count_assets":
{ Args: { "p_category_id"?: string,"p_coverage"?: string,"p_location_id"?: string,"p_status"?: string,"p_status_id"?: string,"p_term"?: string,"p_vendor_id"?: string }; Returns: number
                           },
"count_rule_services":
{ Args: { "p_category_id"?: string,"p_criticality"?: string,"p_location_id"?: string,"p_obligation_type"?: string }; Returns: number
                           },
"create_api_key":
{ Args: { "p_expires_at": string,"p_name": string,"p_user_id": string }; Returns: {
              "id": string,"key": string
            }[]
                           },
"create_asset_with_warranty":
{ Args: { "p_asset": Json,"p_coverages": Json }; Returns: string
                           },
"create_integration_user":
{ Args: { "p_name": string }; Returns: string
                           },
"discard_change_set":
{ Args: { "p_change_set_id": string }; Returns: undefined
                           },
"edit_ticket":
{ Args: { "p_priority"?: string,"p_ticket_id": string,"p_title"?: string }; Returns: undefined
                           },
"explain_access":
{ Args: { "p_asset_id"?: string,"p_domain": string,"p_operation": string,"p_user_id": string }; Returns: {
              "draft": string,"effective_from": string,"effective_to": string,"group_name": string,"note": string,"outcome": string,"scope_profile_id": string,"scope_profile_name": string,"security_group_id": string
            }[]
                           },
"field_domains":
{ Args: { "p_entity": string }; Returns: {
              "code": string,"id": string
            }[]
                           },
"finish_ticket":
{ Args: { "p_certificate_expiry"?: string,"p_cost"?: number,"p_currency"?: string,"p_done_on": string,"p_notes"?: string,"p_outcome"?: string,"p_ticket_id": string,"p_vendor_id"?: string }; Returns: string
                           },
"hold_ticket":
{ Args: { "p_reason": string,"p_ticket_id": string }; Returns: undefined
                           },
"import_commit":
{ Args: { "p_batch_id": string }; Returns: Json
                           },
"import_decide_values":
{ Args: { "p_batch_id": string,"p_decisions": Json }; Returns: Json
                           },
"import_save_mapping":
{ Args: { "p_batch_id": string,"p_mapping": Json,"p_template_id"?: string }; Returns: undefined
                           },
"import_target_catalog":
{ Args: Record<PropertyKey, never>; Returns: {
              "category_id": string,"kind": string,"label": string,"required": boolean,"sort_order": number,"target": string
            }[]
                           },
"import_undo":
{ Args: { "p_batch_id": string }; Returns: Json
                           },
"import_validate":
{ Args: { "p_batch_id": string }; Returns: Json
                           },
"list_assets":
{ Args: { "p_after_id"?: string,"p_after_value"?: string,"p_category_id"?: string,"p_coverage"?: string,"p_limit"?: number,"p_location_id"?: string,"p_sort"?: string,"p_status"?: string,"p_status_id"?: string,"p_term"?: string,"p_vendor_id"?: string }; Returns: {
              "category_id": string | null,
"coverage_state": string | null,
"created_at": string | null,
"created_by": string | null,
"criticality": string | null,
"custom_values": Json | null,
"id": string | null,
"in_service_date": string | null,
"location_changed_at": string | null,
"location_id": string | null,
"location_reason": string | null,
"manufacturer": string | null,
"model": string | null,
"name": string | null,
"oem_vendor_id": string | null,
"om_vendor_id": string | null,
"parent_asset_id": string | null,
"purchase_currency": string | null,
"purchase_date": string | null,
"purchase_value": number | null,
"quantity": number | null,
"serial_number": string | null,
"status": string | null,
"status_changed_at": string | null,
"status_id": string | null,
"status_reason": string | null,
"tag": string | null,
"tenant_id": string | null,
"updated_at": string | null,
"updated_by": string | null
            }[]
                          SetofOptions: {
        from: "*"
        to: "asset_view"
        isOneToOne: false
        isSetofReturn: true
      } },
"list_completions":
{ Args: { "p_after_id"?: string,"p_after_value"?: string,"p_category_id"?: string,"p_coverage"?: string,"p_limit"?: number,"p_location_id"?: string,"p_term"?: string,"p_type"?: string,"p_vendor_id"?: string }; Returns: {
              "asset_id": string,"asset_name": string,"attachments": number,"category_id": string,"cost_amount": number,"cost_currency": string,"done_by_name": string,"done_on": string,"id": string,"in_service_date": string,"location_id": string,"obligation_id": string,"obligation_name": string,"obligation_type": string,"outcome": string,"purchase_currency": string,"purchase_date": string,"purchase_value": number,"tag": string,"ticket_id": string,"ticket_no": number,"ticket_title": string,"vendor_id": string,"vendor_name": string
            }[]
                           },
"list_obligations":
{ Args: { "p_after_id"?: string,"p_after_value"?: string,"p_bucket": string,"p_category_id"?: string,"p_coverage"?: string,"p_limit"?: number,"p_location_id"?: string,"p_term"?: string,"p_type"?: string,"p_vendor_id"?: string }; Returns: {
              "anchor": string,"asset_id": string,"asset_name": string,"category_id": string,"due_state": string,"id": string,"in_service_date": string,"interval_count": number,"interval_unit": string,"last_done_date": string,"location_id": string,"name": string,"next_due_date": string,"obligation_type": string,"purchase_currency": string,"purchase_date": string,"purchase_value": number,"tag": string
            }[]
                           },
"list_tickets":
{ Args: { "p_after_no"?: number,"p_after_priority"?: string,"p_group_id"?: string,"p_limit"?: number,"p_priority"?: string,"p_status"?: string,"p_term"?: string,"p_type"?: string,"p_view": string }; Returns: {
              "asset_id": string,"asset_name": string,"assignee_name": string,"assignee_user_id": string,"fix_by": string,"group_name": string,"held_at": string,"id": string,"priority": string,"respond_by": string,"status": string,"tag": string,"ticket_no": number,"ticket_type": string,"title": string
            }[]
                           },
"location_asset_counts":
{ Args: Record<PropertyKey, never>; Returns: {
              "assets": number,"location_id": string,"overdue": number
            }[]
                           },
"location_status_counts":
{ Args: Record<PropertyKey, never>; Returns: {
              "active": number,"disposed": number,"in_stock": number,"inactive": number,"location_id": string,"overdue": number,"under_maintenance": number
            }[]
                           },
"maintenance_counts":
{ Args: { "p_category_id"?: string,"p_coverage"?: string,"p_location_id"?: string,"p_term"?: string,"p_type"?: string,"p_vendor_id"?: string }; Returns: {
              "completed": number,"due_soon": number,"next_30": number,"next_7": number,"overdue": number,"scheduled": number
            }[]
                           },
"merge_vendor":
{ Args: { "p_from_id": string,"p_into_id": string }; Returns: undefined
                           },
"move_ticket":
{ Args: { "p_assignment_group_id": string,"p_reason": string,"p_ticket_id": string }; Returns: undefined
                           },
"open_planned_ticket":
{ Args: { "p_expected_due"?: string,"p_obligation_id": string }; Returns: {
              "already_open": boolean,"status": string,"ticket_id": string,"ticket_no": number
            }[]
                           },
"preview_asset_tag":
{ Args: { "p_category_id"?: string,"p_location_id"?: string,"p_pattern": string }; Returns: string
                           },
"raise_ticket":
{ Args: { "p_asset_id": string,"p_details"?: string,"p_ticket_type": string,"p_title": string }; Returns: string
                           },
"refuse_ticket":
{ Args: { "p_reason": string,"p_ticket_id": string }; Returns: undefined
                           },
"reopen_ticket":
{ Args: { "p_ticket_id": string }; Returns: undefined
                           },
"resume_ticket":
{ Args: { "p_ticket_id": string }; Returns: undefined
                           },
"revoke_api_key":
{ Args: { "p_key_id": string }; Returns: string
                           },
"save_assignment_group":
{ Args: { "p_backup"?: string,"p_id"?: string,"p_is_active": boolean,"p_lead"?: string,"p_members": (string)[],"p_name": string }; Returns: string
                           },
"save_ticket_default":
{ Args: { "p_default_group_id"?: string,"p_default_lead_days": number }; Returns: undefined
                           },
"save_ticket_rule":
{ Args: { "p_assignment_group_id": string,"p_category_id"?: string,"p_criticality"?: string,"p_id"?: string,"p_is_active": boolean,"p_lead_days"?: number,"p_location_id"?: string,"p_obligation_type"?: string,"p_ticket_type"?: string }; Returns: string
                           },
"save_ticket_sla":
{ Args: { "p_fix_high": number,"p_fix_low": number,"p_fix_medium": number,"p_respond_breakdown": number,"p_respond_planned": number,"p_respond_request": number }; Returns: undefined
                           },
"security_members":
{ Args: Record<PropertyKey, never>; Returns: {
              "display_name": string,"email": string,"kind": string,"status": string,"user_id": string
            }[]
                           },
"select_tenant":
{ Args: { "p_tenant_id": string }; Returns: undefined
                           },
"service_history":
{ Args: { "p_asset_id": string,"p_obligation_id"?: string }; Returns: {
              "advanced": boolean,"certificate_expiry": string,"cost_amount": number,"cost_currency": string,"done_by_name": string,"done_by_user_id": string,"done_on": string,"id": string,"notes": string,"obligation_id": string,"obligation_name": string,"outcome": string,"ticket_id": string,"ticket_no": number,"ticket_title": string,"vendor_id": string,"vendor_name": string
            }[]
                           },
"service_record_attachments":
{ Args: { "p_service_record_id": string }; Returns: {
              "created_at": string,"file_name": string,"id": string,"mime_type": string,"size_bytes": number,"uploaded_by": string
            }[]
                           },
"set_asset_tag_pattern":
{ Args: { "p_pattern": string }; Returns: undefined
                           },
"set_auto_tickets":
{ Args: { "p_on": boolean }; Returns: string
                           },
"set_email_digest":
{ Args: { "p_on": boolean }; Returns: boolean
                           },
"set_group_policies":
{ Args: { "p_group_id": string,"p_operation_ids": (string)[] }; Returns: undefined
                           },
"set_integration_user_status":
{ Args: { "p_status": string,"p_user_id": string }; Returns: string
                           },
"start_ticket":
{ Args: { "p_ticket_id": string }; Returns: undefined
                           },
"swap_ticket_rules":
{ Args: { "p_lower_id": string,"p_upper_id": string }; Returns: undefined
                           },
"take_ticket":
{ Args: { "p_ticket_id": string }; Returns: undefined
                           },
"ticket_assignees":
{ Args: { "p_ticket_id": string }; Returns: {
              "display_name": string,"role": string,"user_id": string
            }[]
                           },
"ticket_attachments":
{ Args: { "p_ticket_id": string }; Returns: {
              "can_remove": boolean,"created_at": string,"file_name": string,"id": string,"object_path": string,"uploaded_by": string
            }[]
                           },
"ticket_counts":
{ Args: { "p_group_id"?: string,"p_priority"?: string,"p_status"?: string,"p_term"?: string,"p_type"?: string }; Returns: {
              "all": number,"mine": number,"my_groups": number,"unassigned": number
            }[]
                           },
"ticket_detail":
{ Args: { "p_ticket_id": string }; Returns: {
              "actions": (string)[],"asset_id": string,"asset_name": string,"assignee_name": string,"assignee_role": string,"assignee_user_id": string,"assignment_group_id": string,"backup_name": string,"created_at": string,"details": string,"finished_at": string,"fix_by": string,"group_name": string,"held_at": string,"id": string,"lead_name": string,"location_id": string,"obligation_due_date": string,"obligation_name": string,"priority": string,"reported_by_name": string,"reported_by_user_id": string,"respond_by": string,"responded_at": string,"status": string,"tag": string,"ticket_no": number,"ticket_type": string,"title": string
            }[]
                           },
"ticket_people":
{ Args: Record<PropertyKey, never>; Returns: {
              "display_name": string,"user_id": string
            }[]
                           },
"ticket_timeline":
{ Args: { "p_ticket_id": string }; Returns: {
              "actor_name": string,"actor_user_id": string,"created_at": string,"data": Json,"id": string,"kind": string,"note": string,"to_name": string
            }[]
                           },
"transfer_asset":
{ Args: { "p_asset_id": string,"p_reason": string,"p_to_location_id": string }; Returns: undefined
                           },
"undo_completion":
{ Args: { "p_service_record_id": string }; Returns: undefined
                           },
"update_tenant_settings":
{ Args: { "p_coverage_expiring_days"?: number,"p_currency_code": string,"p_date_format": string,"p_fiscal_year_start_month": number,"p_locale": string,"p_obligation_due_soon_days"?: number,"p_required_asset_fields": (string)[],"p_time_zone": string }; Returns: undefined
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "public": {
          Enums: {
            
          }
        }
} as const
