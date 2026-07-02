local latex = require("wikiman.latex")

local M = {}

-- Inline spans are marked with sentinel bytes that survive word-wrapping:
-- \1 starts math, \3 starts a link, \4 starts code, \5 starts a citation,
-- \2 ends any span.

-- Wikipedia templates emit invisible formatting characters. Word joiners
-- (U+2060) come in pairs around inline math like 22/7, so those become
-- math sentinels. The rest is stripped: soft hyphen, zero-width space,
-- stray joiners, the invisible operators U+2061-U+2064, and the BOM.
local function preprocess(s)
	-- these characters also arrive entity-encoded; normalize them first
	s = s:gsub("&#8288;", "\226\129\160"):gsub("&#x2060;", "\226\129\160")
	s = s:gsub("&shy;", "\194\173"):gsub("&#173;", "\194\173"):gsub("&#8203;", "\226\128\139")
	s = s:gsub("\226\129\160([^\n]-)\226\129\160", "\1%1\2")
	return (s:gsub("\194\173", ""):gsub("\226\128\139", ""):gsub("\226\129[\160-\164]", ""):gsub("\239\187\191", ""))
end

local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", ndash = "–", minus = "−" }

local function decode_entities(s)
	return (
		s:gsub("&#?x?%w+;", function(e)
			local dec = e:match("^&#(%d+);$")
			local hex = e:match("^&#x(%x+);$")
			local cp = (dec and tonumber(dec)) or (hex and tonumber(hex, 16))
			if cp then
				return cp == 160 and " " or vim.fn.nr2char(cp, true)
			end
			return ENTITIES[e:match("^&(%w+);$")] or e
		end)
	)
end

local VOID = {
	area = true,
	base = true,
	br = true,
	col = true,
	embed = true,
	hr = true,
	img = true,
	input = true,
	link = true,
	meta = true,
	param = true,
	source = true,
	track = true,
	wbr = true,
}

-- Content of these is raw text (CSS/JS), not markup; drop it entirely.
local RAW = { style = true, script = true }

local function parse_attrs(s)
	local attrs = {}
	for name, val in s:gmatch('([%w-]+)%s*=%s*"([^"]*)"') do
		attrs[name] = val
	end
	return attrs
end

-- Parse HTML into a tree of { tag, attrs, children } nodes with string leaves.
-- MediaWiki output is well-formed, so no error recovery is attempted.
local function parse(html)
	local root = { tag = "root", attrs = {}, children = {} }
	local stack = { root }
	local pos = 1
	while true do
		local lt = html:find("<", pos, true)
		local top = stack[#stack]
		if not lt then
			if pos <= #html then
				table.insert(top.children, html:sub(pos))
			end
			break
		end
		if lt > pos then
			table.insert(top.children, html:sub(pos, lt - 1))
		end
		if html:sub(lt, lt + 3) == "<!--" then
			local e = html:find("-->", lt + 4, true)
			pos = (e or #html) + 3
		else
			local gt = html:find(">", lt + 1, true)
			if not gt then
				break
			end
			local tagstr = html:sub(lt + 1, gt - 1)
			pos = gt + 1
			local closing, name = tagstr:match("^(/?)(%w+)")
			if name then
				name = name:lower()
				if closing == "/" then
					for i = #stack, 2, -1 do
						if stack[i].tag == name then
							for _ = i, #stack do
								table.remove(stack)
							end
							break
						end
					end
				elseif RAW[name] then
					local close = html:find("</" .. name, pos, true)
					if close then
						pos = (html:find(">", close, true) or #html) + 1
					else
						pos = #html + 1
					end
				else
					local node = { tag = name, attrs = parse_attrs(tagstr), children = {} }
					table.insert(top.children, node)
					if not VOID[name] and tagstr:sub(-1) ~= "/" then
						table.insert(stack, node)
					end
				end
			end
		end
	end
	return root
end

local SKIP_CLASSES = {
	"mw-editsection",
	"shortdescription",
	"navbox",
	"vertical-navbox",
	"catlinks",
	"toc",
	"mw-jump-link",
	"printfooter",
	"sistersitebox",
	"ambox",
	"sidebar",
	"navigation-not-searchable",
	"mw-cite-backlink",
	"mw-empty-elt",
	"portalbox",
	"metadata",
	"noprint",
	"mw-hidden-catlinks",
}

local function has_class(node, cls)
	local c = node.attrs.class
	return c ~= nil and (" " .. c .. " "):find(" " .. cls .. " ", 1, true) ~= nil
end

local function skipped(node)
	for _, cls in ipairs(SKIP_CLASSES) do
		if has_class(node, cls) then
			return true
		end
	end
	local style = node.attrs.style
	return style ~= nil and style:find("display:%s*none") ~= nil
end

local function find_tag(node, tag)
	for _, child in ipairs(node.children) do
		if type(child) == "table" then
			if child.tag == tag then
				return child
			end
			local found = find_tag(child, tag)
			if found then
				return found
			end
		end
	end
end

-- "/wiki/Foo_%28bar%29#Baz" -> "Foo (bar)"
local function url_to_title(href)
	local path = href:sub(7):gsub("#.*$", "")
	path = path:gsub("%%(%x%x)", function(h)
		return string.char(tonumber(h, 16))
	end)
	return (path:gsub("_", " "))
end

local inline

-- Text content with entities decoded and no new sentinels opened.
local function textcontent(node)
	local out = {}
	inline(node, out, true)
	return table.concat(out)
end

-- Collect the inline text of a node. in_span suppresses opening nested
-- sentinel spans (and external URL suffixes) inside an already-open span.
-- Targets of \3 link spans are appended to links in document order.
inline = function(node, out, in_span, links)
	for _, child in ipairs(node.children) do
		if type(child) == "string" then
			table.insert(out, decode_entities(child))
		elseif not skipped(child) then
			local tag, attrs = child.tag, child.attrs
			if has_class(child, "mwe-math-element") then
				local ann = find_tag(child, "annotation")
				local converted = ann and latex.to_text(textcontent(ann)) or ""
				if converted ~= "" then
					-- keep a space between a formula and preceding text that
					-- hugs it in the markup (e.g. a citation right before)
					local prev = out[#out]
					if prev and prev:gsub("[\1-\6]", ""):match("%S$") then
						table.insert(out, " ")
					end
					if in_span then
						table.insert(out, converted)
					else
						table.insert(out, "\1" .. converted .. "\2")
					end
				end
			elseif has_class(child, "texhtml") and not in_span then
				table.insert(out, "\1")
				inline(child, out, true, links)
				table.insert(out, "\2")
			elseif tag == "code" and not in_span then
				table.insert(out, "\4")
				inline(child, out, true, links)
				table.insert(out, "\2")
			elseif tag == "sup" and (has_class(child, "reference") or has_class(child, "citation")) then
				local t = vim.trim(textcontent(child))
				if t ~= "" then
					table.insert(out, in_span and t or "\5" .. t .. "\2")
				end
			elseif tag == "a" then
				local href = attrs.href or ""
				if href:find("^/wiki/") and not in_span then
					if links then
						table.insert(links, url_to_title(href))
					end
					table.insert(out, "\3")
					inline(child, out, true, links)
					table.insert(out, "\2")
				elseif href:find("^https?://") then
					local t = vim.trim(textcontent(child))
					table.insert(out, t)
					if not in_span and t ~= href then
						table.insert(out, " <" .. href .. ">")
					end
				else
					inline(child, out, in_span, links)
				end
			elseif tag == "br" then
				table.insert(out, " ")
			elseif tag ~= "img" then
				-- block-level boundaries separate words even without whitespace
				local blockish = tag == "div" or tag == "p" or tag == "li" or tag == "dd" or tag == "dt"
				if blockish then
					table.insert(out, " ")
				end
				inline(child, out, in_span, links)
				if blockish then
					table.insert(out, " ")
				end
			end
		end
	end
end

-- Inline text with sentinels, whitespace collapsed. Also returns the
-- link targets, ordered like the \3 spans in the text.
local function block_text(node)
	local out, links = {}, {}
	inline(node, out, false, links)
	return vim.trim(table.concat(out):gsub("%s+", " ")), links
end

-- Plain text: no sentinels, whitespace collapsed. Used for headings and cells.
local function plain_text(node)
	return vim.trim(textcontent(node):gsub("[\1-\6]", ""):gsub("%s+", " "))
end

local function has_visible_text(text)
	return text:gsub("[\1-\6]", ""):match("%S") ~= nil
end

local function table_rows(node, rows)
	for _, child in ipairs(node.children) do
		if type(child) == "table" and not skipped(child) then
			if child.tag == "tr" then
				local cells = {}
				for _, cc in ipairs(child.children) do
					if type(cc) == "table" and (cc.tag == "th" or cc.tag == "td") and not skipped(cc) then
						table.insert(cells, {
							text = plain_text(cc),
							header = cc.tag == "th",
							colspan = tonumber(cc.attrs.colspan) or 1,
							rowspan = tonumber(cc.attrs.rowspan) or 1,
						})
					end
				end
				if #cells > 0 then
					table.insert(rows, cells)
				end
			elseif child.tag == "thead" or child.tag == "tbody" or child.tag == "tfoot" then
				table_rows(child, rows)
			end
		end
	end
end

local function caption_of(node)
	for _, child in ipairs(node.children) do
		if type(child) == "table" and child.tag == "caption" then
			return plain_text(child)
		end
	end
end

-- Infoboxes are layout tables; flatten label/data rows into key/value blocks.
local function infobox(node, blocks)
	local title = caption_of(node)
	if title and title ~= "" then
		table.insert(blocks, { type = "para", text = title })
	end
	local rows = {}
	table_rows(node, rows)
	for _, cells in ipairs(rows) do
		if #cells == 2 and cells[1].header then
			table.insert(blocks, { type = "kv", key = cells[1].text, value = cells[2].text })
		elseif #cells == 1 and cells[1].header and cells[1].text ~= "" then
			table.insert(blocks, { type = "kv", key = cells[1].text, value = "" })
		end
	end
end

local walk, list_items, dl_blocks

list_items = function(node, blocks, depth, ordered)
	local n = 0
	for _, li in ipairs(node.children) do
		if type(li) == "table" and li.tag == "li" and not skipped(li) then
			n = n + 1
			local nested = {}
			local shallow = { tag = "li", attrs = {}, children = {} }
			for _, c in ipairs(li.children) do
				if type(c) == "table" and (c.tag == "ul" or c.tag == "ol" or c.tag == "dl") then
					table.insert(nested, c)
				else
					table.insert(shallow.children, c)
				end
			end
			local text, links = block_text(shallow)
			if has_visible_text(text) then
				table.insert(blocks, {
					type = "item",
					depth = depth,
					marker = ordered and (n .. ".") or "•",
					text = text,
					links = links,
				})
			end
			for _, sub in ipairs(nested) do
				if sub.tag == "dl" then
					dl_blocks(sub, blocks)
				else
					list_items(sub, blocks, depth + 1, sub.tag == "ol")
				end
			end
		end
	end
end

local DD_BLOCKS = { p = true, ul = true, ol = true, dl = true, table = true, blockquote = true, div = true }

dl_blocks = function(node, blocks)
	for _, c in ipairs(node.children) do
		if type(c) == "table" and not skipped(c) then
			if c.tag == "dt" then
				local text, links = block_text(c)
				if has_visible_text(text) then
					table.insert(blocks, { type = "para", text = text, links = links })
				end
			elseif c.tag == "dd" then
				local nested = false
				for _, cc in ipairs(c.children) do
					if type(cc) == "table" and DD_BLOCKS[cc.tag] then
						nested = true
						break
					end
				end
				if nested then
					walk(c, blocks)
				else
					local text, links = block_text(c)
					if has_visible_text(text) then
						table.insert(blocks, { type = "para", text = text, indent = 3, links = links })
					end
				end
			end
		end
	end
end

-- Verbatim text of a <pre> block: entities decoded, line breaks kept.
local function pre_text(node, out)
	for _, child in ipairs(node.children) do
		if type(child) == "string" then
			table.insert(out, decode_entities(child))
		elseif not skipped(child) then
			if child.tag == "br" then
				table.insert(out, "\n")
			else
				pre_text(child, out)
			end
		end
	end
end

-- <pre> keeps its line structure instead of word-wrapping.
local function pre_block(node, blocks)
	local out = {}
	pre_text(node, out)
	local text = table.concat(out):gsub("[\1-\6]", ""):gsub("\t", "    ")
	local lines = vim.split(text, "\n")
	for i, l in ipairs(lines) do
		lines[i] = l:gsub("%s+$", "")
	end
	while lines[1] == "" do
		table.remove(lines, 1)
	end
	while #lines > 0 and lines[#lines] == "" do
		table.remove(lines)
	end
	if #lines > 0 then
		table.insert(blocks, { type = "pre", lines = lines })
	end
end

local HEADING = { h1 = 1, h2 = 2, h3 = 3, h4 = 4, h5 = 5, h6 = 6 }
local RECURSE = { blockquote = true, div = true, section = true, center = true, main = true }

walk = function(node, blocks)
	for _, child in ipairs(node.children) do
		if type(child) == "table" and not skipped(child) then
			local tag = child.tag
			if HEADING[tag] then
				local text = plain_text(child)
				if text ~= "" then
					table.insert(blocks, { type = "heading", level = HEADING[tag], text = text })
				end
			elseif tag == "p" then
				local text, links = block_text(child)
				if has_visible_text(text) then
					table.insert(blocks, { type = "para", text = text, links = links })
				end
			elseif tag == "ul" or tag == "ol" then
				list_items(child, blocks, 1, tag == "ol")
			elseif tag == "dl" then
				dl_blocks(child, blocks)
			elseif tag == "pre" then
				pre_block(child, blocks)
			elseif tag == "table" then
				if has_class(child, "infobox") then
					infobox(child, blocks)
				else
					local rows = {}
					table_rows(child, rows)
					if #rows > 0 then
						table.insert(blocks, { type = "table", caption = caption_of(child), rows = rows })
					end
				end
			elseif tag == "figure" then
				local img = find_tag(child, "img")
				local cap = child.children
				local label
				for _, c in ipairs(cap) do
					if type(c) == "table" and c.tag == "figcaption" then
						label = plain_text(c)
					end
				end
				if not label or label == "" then
					label = img and img.attrs.alt
				end
				if label and label ~= "" then
					table.insert(blocks, { type = "para", text = "\5[image: " .. label .. "]\2" })
				end
			elseif RECURSE[tag] then
				walk(child, blocks)
			end
		end
	end
end

-- Turn rendered article HTML into a flat list of layout blocks.
function M.to_blocks(html)
	local blocks = {}
	walk(parse(preprocess(html)), blocks)
	return blocks
end

return M
