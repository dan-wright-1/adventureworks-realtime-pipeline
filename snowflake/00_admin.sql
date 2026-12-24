-- Run once as ACCOUNTADMIN in Snowsight. Everything after this runs as
-- ADVENTURE_ROLE, which owns this project's warehouse and database and has no
-- access to anything else, so the pipeline can share an account safely.
--
-- First create a key pair and paste the public key (without the BEGIN/END
-- lines) into the ALTER USER statement:
--   openssl genrsa 2048 | openssl pkcs8 -topk8 -nocrypt -out rsa_key.p8
--   openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
use role accountadmin;

create role if not exists adventure_role;
grant role adventure_role to role sysadmin;

-- Caps what this warehouse can spend per month. Monitors react with a lag
-- (about 15 minutes in my testing), so the suspend point sits under the cap.
create resource monitor if not exists adventure_rm
  with credit_quota = 5
       frequency = monthly
       start_timestamp = immediately
  triggers on 50 percent do notify
           on 80 percent do suspend
           on 100 percent do suspend_immediate;

-- An X-Small warehouse that suspends after 60 idle seconds. It only wakes when
-- the load task finds new files (see 02_tasks.sql).
create warehouse if not exists adventure_wh
  warehouse_size = xsmall
  auto_suspend = 60
  auto_resume = true
  initially_suspended = true;
alter warehouse adventure_wh set resource_monitor = adventure_rm;
grant ownership on warehouse adventure_wh to role adventure_role copy current grants;

create database if not exists adventure_db;
grant ownership on database adventure_db to role adventure_role copy current grants;

-- Running tasks needs this account-level privilege.
grant execute task on account to role adventure_role;

-- Service user for the processor and dbt: key-pair sign-in only, no password.
create user if not exists adventure_svc
  type = service
  default_role = adventure_role
  default_warehouse = adventure_wh;
alter user adventure_svc set rsa_public_key = '<paste rsa_key.pub body>';
grant role adventure_role to user adventure_svc;

-- Lets a Snowsight workspace connect to this GitHub repo and no other. Sign-in
-- goes through the Snowflake GitHub App, so no token is stored here. Using a
-- fork? Change the URL.
create api integration if not exists adventure_git
  api_provider = git_https_api
  api_allowed_prefixes = (
    'https://github.com/dan-wright-1/adventureworks-realtime-pipeline',
    'https://github.com/dan-wright-1/adventureworks-realtime-pipeline.git'  -- GitHub's Clone button adds .git
  )
  api_user_authentication = (type = snowflake_github_app)
  enabled = true;
grant usage on integration adventure_git to role adventure_role;

-- Check: RESOURCE_MONITOR should be ADVENTURE_RM and OWNER should be ADVENTURE_ROLE.
show warehouses like 'ADVENTURE_WH';
