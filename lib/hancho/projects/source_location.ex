defmodule Hancho.Projects.SourceLocation do
  @moduledoc false

  use Ash.Resource.Validation

  @github ~r/\A[a-z\d][a-z\d-]*\/(?!\.{1,2}\z)[a-z\d_.-]+\z/i
  @uuid ~r/\A[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}\z/i

  @impl true
  def validate(changeset, _opts, _context) do
    provider = Ash.Changeset.get_attribute(changeset, :provider)
    location = Ash.Changeset.get_attribute(changeset, :location)

    case normalize(provider, location) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, field: :location, message: hint(provider)}
    end
  end

  def normalize("sample", nil), do: {:ok, nil}
  def normalize("github", nil), do: {:error, :missing_repository}
  def normalize("linear", nil), do: {:error, :missing_team}
  def normalize("beadwork", nil), do: {:error, :missing_directory}

  def normalize("github", location) when is_binary(location) do
    if Regex.match?(@github, location),
      do: {:ok, String.downcase(location)},
      else: {:error, :invalid_repository}
  end

  def normalize("linear", location) when is_binary(location) do
    if uuid?(location), do: {:ok, String.downcase(location)}, else: {:error, :invalid_team}
  end

  def normalize("beadwork", location) when is_binary(location) do
    if Path.type(location) == :absolute and not String.contains?(location, <<0>>),
      do: {:ok, Path.expand(location)},
      else: {:error, :invalid_directory}
  end

  def normalize(_, _), do: {:error, :invalid_location}

  def uuid?(id) when is_binary(id), do: Regex.match?(@uuid, id)
  def uuid?(_), do: false

  defp hint("github"), do: "Enter a GitHub repository as owner/repository."
  defp hint("linear"), do: "Enter the UUID of the Linear team."
  defp hint("beadwork"), do: "Enter the absolute path to a Beadwork checkout."
  defp hint(_), do: "Sample work has no location."
end
