select
    employee_id,
    employee_name,
    role,
    team_lead,
    coalesce(is_active, false) as is_active
from {{ ref('src_sales_people') }}
