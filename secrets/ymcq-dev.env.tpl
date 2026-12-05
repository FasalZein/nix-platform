# ymcq dev app env: env template rendered by the secrets-render login agent
# (modules/darwin.nix) into the rendered env file ymcq dev loads.
# Deadbolt references only, by opaque vault and item IDs
# (deadbolt://vault id/item id/field): vault = agent vault, item = the ymcq
# dev app env item (a copy of the item in the project vault).
# Variable names equal ~/Dev/ymcq/.env.tpl; the plain lines are local dev
# settings, not secrets.
# Keep plain values unquoted: secrets-render counts quoted lines as
# rendered references.

# Core
NODE_ENV=development
DATABASE_URL=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/database_url

# Auth / sessions
AUTH_SECRET=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/auth_secret
AUTH_URL=https://web.ymcq.localhost
SESSION_COOKIE_NAME=ymcq_session
CORS_ALLOWLIST=https://web.ymcq.localhost,https://landing.ymcq.localhost,http://localhost:3000,http://localhost:3001,http://localhost:3333,http://localhost:4000,http://localhost:4001

# Backend/API
PORT=4000

# Polar billing (optional — checkout returns a friendly error when unset)
POLAR_API_KEY=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/polar_api_key
POLAR_WEBHOOK_SECRET=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/polar_webhook_secret
POLAR_ENVIRONMENT=sandbox
NEXT_PUBLIC_POLAR_CLIENT_ID=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/next_public_polar_client_id

# Storage (R2/S3-compatible)
R2_ACCESS_KEY_ID=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/r2_access_key_id
R2_SECRET_ACCESS_KEY=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/r2_secret_access_key
R2_ACCOUNT_ID=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/r2_account_id
R2_BUCKET=ymcq-uploads
# R2_ENDPOINT is a reference: it holds the R2 account ID (owner decision on #5).
R2_ENDPOINT=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/r2_endpoint

# Web
NEXT_PUBLIC_APP_URL=http://localhost:3001
NEXT_PUBLIC_API_BASE_URL=http://localhost:4000

# CMS (Payload)
PAYLOAD_SECRET=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/payload_secret
PAYLOAD_PUBLIC_SERVER_URL=http://localhost:4001
PAYLOAD_URL=http://localhost:4001

# Redis
REDIS_HOST=localhost
REDIS_PORT=6380
REDIS_URL=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/redis_url

# Admin API key shared between web and cms
ADMIN_API_KEY=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/admin_api_key

# Email (Resend)
RESEND_API_KEY=deadbolt://b8f5f274/065da59c714620899962efd6edf3ca7c/resend_api_key
