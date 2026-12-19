defmodule Hancho.Flows.Draft do
  use Ash.Resource, otp_app: :hancho, domain: Hancho.Flows, data_layer: AshSqlite.DataLayer

  sqlite do
    table("flow_drafts")
    repo(Hancho.Repo)

    references do
      reference(:owning_project, ignore?: true)
    end
  end

  actions do
    defaults([:read])

    create :create do
      accept([:project, :name, :graph, :layout])
    end

    update :save do
      accept([:graph, :layout])
      require_atomic?(false)
      change(optimistic_lock(:lock_version))
    end

    update :publish do
      accept([:revision_count])
      require_atomic?(false)
      change(optimistic_lock(:lock_version))
    end
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:project, :string, allow_nil?: false)
    attribute(:name, :string, allow_nil?: false, constraints: [max_length: 80])
    attribute(:graph, :map, allow_nil?: false)
    attribute(:layout, :map, allow_nil?: false)
    attribute(:lock_version, :integer, default: 1, allow_nil?: false)
    attribute(:revision_count, :integer, default: 0, allow_nil?: false)
  end

  relationships do
    belongs_to :owning_project, Hancho.Projects.Project do
      define_attribute?(false)
      source_attribute(:project)
      destination_attribute(:slug)
    end
  end
end
