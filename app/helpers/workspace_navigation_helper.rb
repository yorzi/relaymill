module WorkspaceNavigationHelper
  def navigation_workspace
    # A shareable help page must omit workspace names and extension links.
    return if content_for?(:standalone_guide)

    return current_membership&.workspace if content_for?(:workspace_home) || content_for?(:workspace_navigation)
    return unless @workspace && @workspace.id == current_membership&.workspace_id
    return unless params[:workspace_id] == @workspace.id.to_s

    @workspace
  end

  def workspace_destination(label, path, **options)
    current = if request.path == path
      "page"
    elsif path != main_app.root_path && request.path.start_with?("#{path}/")
      "location"
    end
    link_to label, path, aria: { current: current }, **options
  end
end
