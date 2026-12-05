# 9router secrets: env template rendered by the secrets-render login agent
# (modules/darwin.nix) into the rendered env file that the 9router agent loads.
# Deadbolt references only, by opaque vault and item IDs
# (deadbolt://vault id/item id/field): vault = agent vault, item = the item
# that holds the 9router env.
JWT_SECRET=deadbolt://b8f5f274/ee9ac459c0a31d8723765a402731a139/jwt_secret
INITIAL_PASSWORD=deadbolt://b8f5f274/ee9ac459c0a31d8723765a402731a139/initial_password
API_KEY_SECRET=deadbolt://b8f5f274/ee9ac459c0a31d8723765a402731a139/api_key_secret
MACHINE_ID_SALT=deadbolt://b8f5f274/ee9ac459c0a31d8723765a402731a139/machine_id_salt
