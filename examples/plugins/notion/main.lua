-- Puts a note or a link on a page in Notion, with the person's own key.
-- Make a key at https://www.notion.so/my-integrations and share the page with it. "page" is the page's id: the last
-- 32 letters of its address.
local MOST = 1900 -- Notion takes 2000 letters in one block

local function blocks(text)
  local out = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    while #line > 0 do
      -- Not in the middle of a letter.
      local to = math.min(#line, MOST)
      while to < #line and to > 1 and (line:byte(to + 1) & 0xC0) == 0x80 do to = to - 1 end
      out[#out + 1] = {
        object = "block",
        type = "paragraph",
        paragraph = { rich_text = { { type = "text", text = { content = line:sub(1, to) } } } },
      }
      line = line:sub(to + 1)
      if #out == 100 then return out end
    end
  end
  return out
end

local function run(thing)
  local text = thing.text
  if thing.note ~= "" then text = text .. "\n" .. thing.note end
  if thing.url ~= "" then text = thing.url .. "\n" .. text end
  local title = thing.name ~= "" and thing.name or "From yfme"
  local answer = yfme.fetch {
    url = "https://api.notion.com/v1/pages",
    method = "POST",
    headers = {
      ["Authorization"] = "Bearer " .. (yfme.secret("key") or ""),
      ["Notion-Version"] = "2022-06-28",
      ["Content-Type"] = "application/json",
    },
    body = yfme.json {
      parent = { page_id = yfme.secret("page") },
      properties = { title = { { text = { content = title:sub(1, MOST) } } } },
      children = blocks(text),
    },
  }
  if answer.status == 401 then return { say = "Notion did not take the key" } end
  if answer.status == 404 then return { say = "Share the page with your integration first" } end
  if answer.status ~= 200 then return { say = "Notion said no (" .. answer.status .. ")" } end
  return { say = "It is in Notion" }
end

return {
  buttons = {
    { id = "send", label = "Send to Notion", kinds = { "text", "note", "list", "link", "reel" }, run = run },
  },
  steps = {
    { id = "send", label = "Send to Notion", run = run },
  },
}
