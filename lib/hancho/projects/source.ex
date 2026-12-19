defmodule Hancho.Projects.Source do
  @moduledoc "One work source and its location within a project."

  use Ash.Resource, otp_app: :hancho, domain: Hancho.Projects, data_layer: AshSqlite.DataLayer

  sqlite do
    table("project_sources")
    repo(Hancho.Repo)
  end

  actions do
    defaults([:read, :destroy])

    create :create do
      accept([:project_slug, :provider, :location])
      validate({Hancho.Projects.SourceLocation, []})
    end
  end

  attributes do
    attribute(:provider, :string,
      primary_key?: true,
      allow_nil?: false,
      constraints: [match: ~r/\A(sample|github|linear|beadwork)\z/]
    )

    attribute(:location, :string, constraints: [max_length: 4096])
  end

  relationships do
    belongs_to :project, Hancho.Projects.Project do
      attribute_type(:string)
      source_attribute(:project_slug)
      destination_attribute(:slug)
      primary_key?(true)
      allow_nil?(false)
    end
  end
end
