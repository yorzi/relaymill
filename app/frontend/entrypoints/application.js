import "@hotwired/turbo-rails"
import { Application } from "@hotwired/stimulus"
import ConnectionController from "../controllers/connection_controller"
import McpAccessController from "../controllers/mcp_access_controller"
import ReportController from "../controllers/report_controller"
import SegmentsController from "../controllers/segments_controller"

const application = Application.start()
application.register("connection", ConnectionController)
application.register("mcp-access", McpAccessController)
application.register("report", ReportController)
application.register("segments", SegmentsController)
