defmodule HanchoWeb.FlowHTML do
  use HanchoWeb, :html

  def editor(assigns) do
    ~H"""
    <link rel="stylesheet" href="/assets/flow-editor.css" />
    <main
      id="flow-editor"
      data-order-id={@order_id}
      data-api-base={~p"/projects/#{@project.slug}/flow-api"}
      data-flow-path={~p"/projects/#{@project.slug}/flows"}
      data-project-path={~p"/projects/#{@project.slug}"}
      data-project-name={@project.name}
    >
      <p>Loading Flow Editor…</p>
    </main>
    <script type="module" src="/assets/flow-editor.js">
    </script>
    """
  end
end
