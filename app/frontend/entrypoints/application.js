import "@hotwired/turbo-rails"
import { Application } from "@hotwired/stimulus"
import ConnectionController from "../controllers/connection_controller"
import SegmentsController from "../controllers/segments_controller"

const application = Application.start()
application.register("connection", ConnectionController)
application.register("segments", SegmentsController)
