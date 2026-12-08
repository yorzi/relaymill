module ContactImportUpload
  def create
    params[:mode] = "review" if params[:resource] == "contacts" && params[:mode] == "import"
    super
  end
end
