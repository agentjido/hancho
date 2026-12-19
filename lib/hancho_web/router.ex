defmodule HanchoWeb.Router do
  use HanchoWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {HanchoWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :local_flow do
    plug HanchoWeb.FlowAccess
  end

  pipeline :flow_api do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", HanchoWeb do
    pipe_through :browser

    get "/", PageController, :home
    post "/orders/:id/start", PageController, :start
    post "/orders/:id/resume", PageController, :resume
    post "/orders/:id/review", PageController, :review

    get "/projects/new", ProjectController, :new
    post "/projects", ProjectController, :create
    get "/projects/:project/settings", ProjectController, :edit
    post "/projects/:project/settings", ProjectController, :update
    get "/projects/:project", PageController, :project
    post "/projects/:project/orders/:id/start", PageController, :start
    post "/projects/:project/orders/:id/resume", PageController, :resume
    post "/projects/:project/orders/:id/review", PageController, :review
  end

  for path <- ["/flows", "/projects/:project/flows"] do
    scope path, HanchoWeb do
      pipe_through [:local_flow, :browser]
      get "/", FlowController, :editor
      get "/runs/:order_id", FlowController, :run_page
    end
  end

  for path <- ["/flow-api", "/projects/:project/flow-api"] do
    scope path, HanchoWeb do
      pipe_through [:local_flow, :flow_api]
      get "/", FlowController, :index
      get "/built-in", FlowController, :built_in
      get "/drafts/:id", FlowController, :show
      post "/drafts", FlowController, :create
      put "/drafts/:id", FlowController, :save
      post "/drafts/:id/validate", FlowController, :validate
      post "/drafts/:id/publish", FlowController, :publish
      get "/revisions/:id", FlowController, :revision
      put "/active", FlowController, :select
      get "/runs/:order_id", FlowController, :run
      post "/runs/:order_id/review", FlowController, :review
      get "/runs/:order_id/receipt", FlowController, :receipt
    end
  end
end
