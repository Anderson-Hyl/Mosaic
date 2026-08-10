import Foundation

/// The control socket's command set, described as MCP tools.
///
/// One tool per command and nothing more: the socket is already the vocabulary
/// for driving the app, and a second, higher-level vocabulary on top of it
/// would be a place for the two to disagree. Composition belongs in whatever is
/// calling — a script, or a model.
///
/// Tool names carry an underscore where the command carries a dot, so the
/// mapping is a table rather than a string substitution that has to be guessed
/// at from either end.
public enum ToolCatalog {
  public struct Property: Sendable {
    public let name: String
    public let type: String
    public let summary: String
    public var items: String?

    public init(_ name: String, _ type: String, _ summary: String, items: String? = nil) {
      self.name = name
      self.type = type
      self.summary = summary
      self.items = items
    }
  }

  public struct Tool: Sendable {
    public let name: String
    public let command: String
    public let summary: String
    public let properties: [Property]
    public var required: [String] = []

    public var schema: [String: Any] {
      var fields: [String: Any] = [:]
      for property in properties {
        var field: [String: Any] = [
          "type": property.type,
          "description": property.summary,
        ]
        if let items = property.items { field["items"] = ["type": items] }
        fields[property.name] = field
      }
      var schema: [String: Any] = ["type": "object", "properties": fields]
      if !required.isEmpty { schema["required"] = required }
      return schema
    }

    public var descriptor: [String: Any] {
      ["name": name, "description": summary, "inputSchema": schema]
    }
  }

  /// Where to act. World coordinates are the ones to reach for: a point on the
  /// canvas means the same place whatever the camera is doing, so a layout does
  /// not have to be restated every time the view moves.
  private static let point = [
    Property("worldX", "number", "Where on the canvas, in world coordinates."),
    Property("worldY", "number", "Where on the canvas, in world coordinates."),
    Property(
      "x", "number",
      "Where in the canvas view, in points right of its top-left corner. Only for acting on something already on screen; prefer worldX."
    ),
    Property(
      "y", "number",
      "Where in the canvas view, in points below its top-left corner. Only for acting on something already on screen; prefer worldY."
    ),
  ]

  private static let modifiers = Property(
    "modifiers", "string",
    "Held keys, joined by +: cmd, shift, opt, ctrl."
  )

  public static let tools: [Tool] = [
    Tool(
      name: "ping",
      command: "ping",
      summary: "Check that Mosaic is running with its Debug control socket open.",
      properties: []
    ),
    Tool(
      name: "window_size",
      command: "window.size",
      summary: """
        Set the window to a known size, centred on its screen and clamped to it. \
        Do this before composing anything: the window opens at a hard-coded size \
        and only later restores its saved frame, so a size read on launch is \
        about to change. Returns the resulting canvas size.
        """,
      properties: [
        Property("width", "number", "Window width in points. Defaults to filling the screen."),
        Property("height", "number", "Window height in points. Defaults to filling the screen."),
      ]
    ),
    Tool(
      name: "canvas_info",
      command: "canvas.info",
      summary: """
        The canvas view's size in points — the viewport, not an extent of the \
        canvas, which is unbounded. Also reports how many context menu levels \
        are open.
        """,
      properties: []
    ),
    Tool(
      name: "canvas_tiles",
      command: "canvas.tiles",
      summary:
        "Every tile on the canvas with its id, kind, title and world frame. The way to check what actually landed.",
      properties: []
    ),
    Tool(
      name: "camera_info",
      command: "camera.info",
      summary: "Where the camera is looking, in world coordinates, and at what zoom.",
      properties: []
    ),
    Tool(
      name: "camera_to",
      command: "camera.to",
      summary: """
        Glide the camera to a world point and zoom, easing the whole way — the \
        same move a pan-and-zoom gesture makes. Blocks until it has arrived. \
        Below zoom 0.35 tiles fall to the thumbnail tier, where a terminal \
        detaches and stops drawing entirely.
        """,
      properties: [
        Property("x", "number", "World x to centre on. Defaults to holding the current centre."),
        Property("y", "number", "World y to centre on. Defaults to holding the current centre."),
        Property("zoom", "number", "Target zoom. Defaults to holding the current zoom."),
        Property("seconds", "number", "How long the glide takes. Defaults to 0.9."),
      ]
    ),
    Tool(
      name: "click",
      command: "click",
      summary: "Click the canvas, through the window's real event path.",
      properties: point + [
        Property("right", "boolean", "Right-click instead, which opens the create menu."),
        modifiers,
      ]
    ),
    Tool(
      name: "drag",
      command: "drag",
      summary: """
        Press, move in steps, release. The intermediate positions are real, so \
        the canvas highlights what the drop would land in exactly as it does \
        under a hand.
        """,
      properties: [
        Property("worldFromX", "number", "Where the drag starts, in world coordinates."),
        Property("worldFromY", "number", "Where the drag starts, in world coordinates."),
        Property("worldToX", "number", "Where the drag ends, in world coordinates."),
        Property("worldToY", "number", "Where the drag ends, in world coordinates."),
        Property("fromX", "number", "Where the drag starts, in canvas view points."),
        Property("fromY", "number", "Where the drag starts, in canvas view points."),
        Property("toX", "number", "Where the drag ends, in canvas view points."),
        Property("toY", "number", "Where the drag ends, in canvas view points."),
        Property("steps", "integer", "How many intermediate moves to send. Defaults to 12."),
        modifiers,
      ]
    ),
    Tool(
      name: "scroll",
      command: "scroll",
      summary: "Send a scroll wheel event at a point on the canvas.",
      properties: point + [
        Property("deltaY", "number", "Scroll distance. Positive scrolls one way, negative the other."),
        modifiers,
      ],
      required: ["deltaY"]
    ),
    Tool(
      name: "menu_open",
      command: "menu.open",
      summary: "Right-click to open the create menu, and report how many levels are showing.",
      properties: point
    ),
    Tool(
      name: "menu_hover",
      command: "menu.hover",
      summary: "Hover a row of the open menu, which opens its submenu if it has one.",
      properties: [Property("id", "string", "Row id, for example mosaic.agent.")],
      required: ["id"]
    ),
    Tool(
      name: "menu_select",
      command: "menu.select",
      summary: "Activate a row of the open menu.",
      properties: [
        Property("id", "string", "Row id, for example note, terminal, or mosaic.agent.claude.")
      ],
      required: ["id"]
    ),
    Tool(
      name: "menu_back",
      command: "menu.back",
      summary: "Step back out of a submenu, as Escape does.",
      properties: []
    ),
    Tool(
      name: "tile_create",
      command: "tile.create",
      summary: """
        Make a tile where a person would: open the create menu at a point and \
        activate a row. The new tile is centred on that point and takes focus. \
        An agent tile opens a terminal in the room's folder and types the \
        agent's own command into it.
        """,
      properties: point + [
        Property("kind", "string", "Tile kind: note, terminal, web, image, code."),
        Property("agent", "string", "Agent to open instead of a plain kind: claude, codex, grok."),
        Property(
          "viaSubmenu", "boolean",
          "Reach the agent through the Agent submenu rather than its top-level row. Same tile either way — this is about what the recording shows."
        ),
        Property("dwell", "number", "Seconds to leave the menu open before choosing. Defaults to 0.45."),
      ]
    ),
    Tool(
      name: "tile_text",
      command: "tile.text",
      summary:
        "What a terminal or agent tile is showing. Empty when the tile has no live shell or is not being drawn.",
      properties: [
        Property(
          "title", "string",
          "Match a tile whose title contains this, latest first. Defaults to the focused tile."
        )
      ]
    ),
    Tool(
      name: "file_drop",
      command: "file.drop",
      summary: """
        Drop files on the canvas, running the canvas's own dragging destination \
        so the region highlight and the placement are the shipping ones. Images \
        and source files become image and code tiles that reference the file \
        where it lies rather than copying it.
        """,
      properties: point + [
        Property("path", "string", "One file to drop."),
        Property("paths", "array", "Several files to drop, cascading as they land.", items: "string"),
      ]
    ),
    Tool(
      name: "type_text",
      command: "type",
      summary: """
        Type into whatever holds the keyboard, one character at a time at a \
        human rate, through the responder chain — so the caret, the debounced \
        save and a shell's own input all behave as they do under a keyboard.
        """,
      properties: [
        Property("text", "string", "What to type."),
        Property("charactersPerSecond", "number", "Typing rate. Defaults to 14."),
      ],
      required: ["text"]
    ),
    Tool(
      name: "key_press",
      command: "key",
      summary: "Press one key.",
      properties: [
        Property("name", "string", "Key name: return, escape, tab, delete, or a single character."),
        modifiers,
      ],
      required: ["name"]
    ),
    Tool(
      name: "wait",
      command: "wait",
      summary: "Do nothing for a while, letting the app run.",
      properties: [Property("seconds", "number", "How long to wait. Defaults to 0.5.")]
    ),
    Tool(
      name: "wait_text",
      command: "wait.text",
      summary: """
        Wait until a terminal or agent tile prints one of several strings, and \
        report which arrived. Waiting on what a shell actually printed is what \
        replaces guessing at a sleep. Several needles at once avoids choosing \
        between a timeout too short for a slow agent and one that stalls \
        whenever the thing never comes — "the trust prompt, or else the shell \
        prompt" has neither problem. A timeout is not an error: read `found`.
        """,
      properties: [
        Property("text", "string", "One string to wait for."),
        Property("texts", "array", "Several strings, any of which ends the wait.", items: "string"),
        Property("seconds", "number", "How long to wait before giving up. Defaults to 30."),
        Property(
          "title", "string",
          "Match a tile whose title contains this. Defaults to the focused tile."
        ),
      ]
    ),
  ]

  public static func tool(named name: String) -> Tool? {
    tools.first { $0.name == name }
  }
}
