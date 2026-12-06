import "@hotwired/turbo-rails"
import { Application } from "@hotwired/stimulus"
import ConnectionController from "../controllers/connection_controller"

const application = Application.start()
application.register("connection", ConnectionController)
