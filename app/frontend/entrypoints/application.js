import "@hotwired/turbo-rails"
import { Application } from "@hotwired/stimulus"
import BroadcastReferenceController from "../controllers/broadcast_reference_controller"
import ConnectionController from "../controllers/connection_controller"
import McpAccessController from "../controllers/mcp_access_controller"
import RailController from "../controllers/rail_controller"
import ReportController from "../controllers/report_controller"
import ScheduleTimeController from "../controllers/schedule_time_controller"
import SegmentsController from "../controllers/segments_controller"

const application = Application.start()
application.register("broadcast-reference", BroadcastReferenceController)
application.register("connection", ConnectionController)
application.register("mcp-access", McpAccessController)
application.register("rail", RailController)
application.register("report", ReportController)
application.register("schedule-time", ScheduleTimeController)
application.register("segments", SegmentsController)
