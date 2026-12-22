-- Prints a thing on this computer's own printer: as a button, and as a step for rules.
local function run(thing)
  yfme.print(thing.id)
  return { say = "Sent to the printer" }
end

return {
  buttons = {
    { id = "print", label = "Print it", kinds = { "photo", "file", "scan", "note", "text", "list" }, run = run },
  },
  steps = {
    { id = "print", label = "Print it", run = run },
  },
}
