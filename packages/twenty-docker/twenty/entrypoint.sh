#!/bin/sh
set -e

run_psql() {
  psql "$PG_DATABASE_URL" -tAc "$1"
}

has_core_workspace_table() {
  run_psql "SELECT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'core' AND table_name = 'workspace')"
}

reset_corrupt_core_schema_if_needed() {
  if [ "$(has_core_workspace_table)" = "t" ]; then
    return
  fi

  has_core_schema=$(run_psql \
    "SELECT EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'core')")

  if [ "$has_core_schema" = "t" ]; then
    echo "WARNING: Incomplete database detected (core schema exists without workspace table). Resetting core schema..."
    run_psql "DROP SCHEMA IF EXISTS core CASCADE"
  fi
}

setup_and_migrate_db() {
  if [ "${DISABLE_DB_MIGRATIONS}" = "true" ]; then
    echo "Database setup and migrations are disabled, skipping..."
    return
  fi

  echo "Running database setup and migrations..."

  reset_corrupt_core_schema_if_needed

  if [ "$(has_core_workspace_table)" = "f" ]; then
    echo "Database appears to be empty, running migrations."
    yarn database:init:prod
  fi

  if [ "$(has_core_workspace_table)" = "f" ]; then
    echo "ERROR: Database initialization failed — core.workspace table was not created."
    echo "Wipe the database volume and restart: docker compose down -v"
    exit 1
  fi

  if ! yarn command:prod cache:flush; then
    echo "Warning: Failed to flush cache before upgrade, but continuing startup..."
  fi

  if ! yarn command:prod upgrade; then
    echo "Warning: Upgrade completed with errors. Some workspaces may not be fully migrated. Check logs for details."
  fi

  if ! yarn command:prod cache:flush; then
    echo "Warning: Failed to flush cache after upgrade, but continuing startup..."
  fi

  echo "Successfully migrated DB!"
}

register_background_jobs() {
  if [ "${DISABLE_CRON_JOBS_REGISTRATION}" = "true" ]; then
    echo "Cron job registration is disabled, skipping..."
    return
  fi

  echo "Registering background sync jobs..."
  if yarn command:prod cron:register:all; then
    echo "Successfully registered all background sync jobs!"
  else
    echo "Warning: Failed to register background jobs, but continuing startup..."
  fi
}

setup_and_migrate_db
register_background_jobs

# Continue with the original Docker command
exec "$@"
