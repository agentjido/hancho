defmodule Hancho.Repo.Migrations.Projects do
  use Ecto.Migration

  def up do
    create table(:projects, primary_key: false) do
      add(:created_at, :utc_datetime_usec, null: false)
      add(:legacy_sources, :boolean, null: false)
      add(:name, :text, null: false)
      add(:slug, :text, null: false, primary_key: true)
    end

    execute("""
    INSERT INTO projects (slug, name, legacy_sources, created_at)
    SELECT project, CASE WHEN project = 'demo' THEN 'Demo project' ELSE project END,
      project = 'demo', CURRENT_TIMESTAMP
    FROM (
      SELECT 'demo' AS project
      UNION SELECT project FROM work_orders
      UNION SELECT project FROM flow_drafts
      UNION SELECT project FROM flow_project_bindings
    )
    """)

    create table(:project_sources, primary_key: false) do
      add(
        :project_slug,
        references(:projects,
          column: :slug,
          name: "project_sources_project_slug_fkey",
          type: :text
        ),
        primary_key: true,
        null: false
      )

      add(:location, :text)
      add(:provider, :text, null: false, primary_key: true)
    end
  end

  def down do
    drop(table(:project_sources))
    drop(table(:projects))
  end
end
