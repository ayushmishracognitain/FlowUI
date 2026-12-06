/// The `thread` template, kept in its own file so the template list stays short.
extension PlaygroundTemplates {
    static let thread = Template(name: "thread", json: wrap("""
        {
          "type": "thread",
          "id": "reading_group",
          "layout": {
            "margin": { "left": 16, "right": 16 },
            "padding": { "top": 4, "bottom": 4 },
            "corner_radius": 18,
            "background": { "hex": "#FFFFFF", "dark_hex": "#1C1C1E" },
            "border": { "width": 1, "color": { "hex": "#E5E5EA", "dark_hex": "#2E2E32" } }
          },
          "data": {
            "root": {
              "type": "title_block",
              "id": "q",
              "layout": { "padding": { "top": 12, "left": 16, "right": 16, "bottom": 12 } },
              "data": { "title": "Is Walden a memoir?", "subtitle": "Asha" }
            },
            "replies": [
              {
                "widget": {
                  "type": "title_block",
                  "id": "r1",
                  "layout": { "padding": { "top": 10, "right": 16, "bottom": 10 } },
                  "data": { "title": "More of an argument", "subtitle": "Jon" }
                },
                "replies": [
                  {
                    "widget": {
                      "type": "title_block",
                      "id": "r1a",
                      "layout": { "padding": { "top": 10, "right": 16, "bottom": 10 } },
                      "data": { "title": "Both, I think", "subtitle": "Lea" }
                    }
                  }
                ]
              },
              {
                "widget": {
                  "type": "title_block",
                  "id": "r2",
                  "layout": { "padding": { "top": 10, "right": 16, "bottom": 10 } },
                  "data": { "title": "A year told as two", "subtitle": "Priya" }
                }
              }
            ],
            "connector": {
              "color": { "hex": "#D1D1D6", "dark_hex": "#48484D" },
              "width": 2, "indent": 32, "line_offset": 20, "line_start": 24,
              "elbow_end": 0, "elbow_radius": 10
            }
          }
        }
        """))
}
