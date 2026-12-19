defmodule Hancho.Flows.ProjectBinding do
  use Ash.Resource, otp_app: :hancho, domain: Hancho.Flows, data_layer: AshSqlite.DataLayer

  sqlite do
    table("flow_project_bindings")
    repo(Hancho.Repo)

    references do
      reference(:owning_project, ignore?: true)
    end
  end

  actions do
    defaults([:read])

    create :select do
      accept([:project, :revision_id])
      upsert?(true)
      upsert_fields([:revision_id])
    end
  end

  attributes do
    attribute(:project, :string, primary_key?: true, allow_nil?: false)
  end

  relationships do
    belongs_to :owning_project, Hancho.Projects.Project do
      define_attribute?(false)
      source_attribute(:project)
      destination_attribute(:slug)
    end

    belongs_to(:revision, Hancho.Flows.Revision)
  end
end
