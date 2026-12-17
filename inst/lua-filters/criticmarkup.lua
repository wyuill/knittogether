--[[
Turn Word tracked changes and comments into CriticMarkup.

Used by knittogether::convert_markdown(track_changes = "all"), which reads the .docx with
`--track-changes=all`. Pandoc then marks insertions, deletions and comments as spans with the classes
`insertion`, `deletion`, `comment-start` and `comment-end`. This filter writes them as
  {++inserted++}  {--deleted--}  {==commented text==}{>>Author: comment<<}

Adapted from criticmarkup.lua in the redoc package (https://github.com/tribalxg/redoc) by Noam Ross.
Changes from the original: CriticMarkup is written without padding spaces inside the delimiters, and each
comment keeps its author.

Original licence:

MIT License

Copyright (c) 2025 redoc authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]

local comments = {}

local function raw(text)
  return pandoc.RawInline(FORMAT, text)
end

return {
  {
    Span = function(elem)
      local class = elem.classes[1]

      if class == "insertion" then
        return { raw("{++") } .. elem.content .. { raw("++}") }
      elseif class == "deletion" then
        return { raw("{--") } .. elem.content .. { raw("--}") }
      elseif class == "comment-start" then
        comments[elem.attributes["id"]] = elem
        return raw("{==")
      elseif class == "comment-end" then
        local comment = comments[elem.attributes["id"]]
        if comment == nil then
          return raw("")
        end
        if #comment.content == 0 then
          return raw("==}")
        end
        local author = comment.attributes["author"]
        local prefix = "==}{>>"
        if author ~= nil and author ~= "" then
          prefix = prefix .. author .. ": "
        end
        return { raw(prefix) } .. comment.content .. { raw("<<}") }
      end

      return nil
    end
  }
}
