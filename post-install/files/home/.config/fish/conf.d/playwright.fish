# playwright-cli and the playwright MCP server default to Google Chrome, which this setup
# does not install: point them at the system Chromium.
set -gx PLAYWRIGHT_MCP_EXECUTABLE_PATH /usr/bin/chromium
