select
    opportunity_id,
    opportunity_name,
    owner_id,
    amount,
    cast(created_at as timestamp) as created_at,
    coalesce(is_test_record, false) as is_test_record
from {{ ref('src_crm_opportunities') }}
