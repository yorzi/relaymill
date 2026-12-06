import { defineConfig } from "vite"
import RubyPlugin from "vite-plugin-ruby"

export default defineConfig({ plugins: [RubyPlugin()], server: { host: "127.0.0.1" } })
