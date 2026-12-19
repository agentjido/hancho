defmodule Hancho.Projects.Project do
  @moduledoc "A project owns work sources, work orders, and a default flow selection."

  use Ash.Resource, otp_app: :hancho, domain: Hancho.Projects, data_layer: AshSqlite.DataLayer

  sqlite do
    table("projects")
    repo(Hancho.Repo)
  end

  actions do
    defaults([:read])

    create :create do
      accept([:slug, :name])
    end

    update :configure do
      accept([:name])
      require_atomic?(false)
      change(set_attribute(:legacy_sources, false))
    end
  end

  attributes do
    attribute(:slug, :string,
      primary_key?: true,
      allow_nil?: false,
      constraints: [max_length: 80, match: ~r/\A(?!new\z)[a-z0-9]+(?:-[a-z0-9]+)*\z/]
    )

    attribute(:name, :string, allow_nil?: false, constraints: [max_length: 80])
    attribute(:legacy_sources, :boolean, allow_nil?: false, default: false)
    create_timestamp(:created_at)
  end

  relationships do
    has_many :sources, Hancho.Projects.Source do
      source_attribute(:slug)
      destination_attribute(:project_slug)
    end

    has_many :work_orders, Hancho.Work.WorkOrder do
      source_attribute(:slug)
      destination_attribute(:project)
    end

    has_many :flow_drafts, Hancho.Flows.Draft do
      source_attribute(:slug)
      destination_attribute(:project)
    end

    has_one :flow_binding, Hancho.Flows.ProjectBinding do
      source_attribute(:slug)
      destination_attribute(:project)
    end
  end
end
