# Plugins

A plugin is a small program that adds buttons to **Hold** and steps to **Rules**. It gets a thing and can give one back. It runs on your
computer or phone, inside yfme, and can do only what you allowed. There is no store: you add one from a folder or a zip
under **Rules, Plugins**.

## What it is made of

A folder with `plugin.json` and one file in Lua 5.4.

```json
{
  "id": "shout",
  "name": "Shout",
  "version": "1.0",
  "icon": "megaphone",
  "about": "Makes a text loud.",
  "permissions": [],
  "main": "main.lua"
}
```

`id` is made of small letters, digits and `-`. `icon` is the name of a [Phosphor](https://phosphoricons.com) icon.

```lua
return {
  buttons = {
    {
      id = "up",
      label = "Shout it",
      kinds = { "text", "note" },          -- leave it out for every kind
      run = function(thing)
        return { text = thing.text:upper(), say = "Done" }
      end,
    },
  },
  steps = {},                              -- the same, for "then" in a rule
}
```

## What it gets

`thing.id`, `kind`, `at` (milliseconds), `name`, `title`, `text`, `note`, `url`, `words` (read in a picture or a page), `tags` (a list), `files` (a list of `name` and
`size`). Hidden things are never given to a plugin.

## What it can give back

Nothing, or a table with any of these. `text` or `body` makes a new thing; the one it came from is never changed.

| | |
|---|---|
| `text`, `title`, `kind` | the new thing |
| `body`, `name` | a file with these bytes and this name |
| `say` | a short line shown to the person |

## What it can call, with a permission

| Permission | Call |
|---|---|
| `files` | `yfme.file(thing.id, n)`: the bytes of the n-th file, up to 40 MB |
| `net:api.example.org` | `yfme.fetch { url =, method =, headers =, body = }` gives `status` and `body`. Only `https`, only that host. |
| `run:lp` | `yfme.run("lp", { "-d", "Office" }, input)` runs that program with those arguments and gives what it wrote. Computers only. |
| `print` | `yfme.print(thing.id)` |
| `secret:key` | `yfme.secret("key")`: something only you know, like an API key. yfme asks you for it once and keeps it in the system's safe storage. |

Always there: `yfme.json(value)`, `yfme.parse(text)`, and Lua's `string`, `table`, `math` and `utf8`. There is no `io`, `os`, `require` or `load`.

A call may run for 200 ms and use 64 MB. Waiting for the network or a program does not count. A new version that wants more permissions asks
again, and does nothing before that. Removing a plugin removes its files and its keys.

Two examples are in `examples/plugins`: `print` and `notion`.
