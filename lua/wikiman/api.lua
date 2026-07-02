local M = {}

local CURL = { "curl", "-s", "--fail", "--max-time", "15", "-A", "wikiman.nvim" }

local function encode(s)
	return (s:gsub("[^%w%-%._~]", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function api_url(lang, params)
	local parts = {}
	for k, v in pairs(params) do
		table.insert(parts, k .. "=" .. encode(v))
	end
	return string.format("https://%s.wikipedia.org/w/api.php?%s", lang, table.concat(parts, "&"))
end

local function search_url(prefix, lang)
	return api_url(lang, { action = "opensearch", format = "json", limit = "10", search = prefix })
end

-- Async GET; cb(data) on success, cb(nil, err) on failure. cb runs on the main loop.
local function request(url, cb)
	local cmd = vim.list_extend(vim.deepcopy(CURL), { url })
	local ok = pcall(vim.system, cmd, { text = true }, function(out)
		vim.schedule(function()
			if out.code ~= 0 then
				return cb(nil, ("request failed (curl exit %d)"):format(out.code))
			end
			local decoded, data = pcall(vim.json.decode, out.stdout)
			if not decoded then
				return cb(nil, "could not parse API response")
			end
			cb(data)
		end)
	end)
	if not ok then
		vim.schedule(function()
			cb(nil, "could not run curl (is it installed?)")
		end)
	end
end

-- Fetch a full article as plain text. cb(page) where page has .title and
-- .extract; cb(nil, "not_found") if the article does not exist.
function M.fetch(title, lang, cb)
	local url = api_url(lang, {
		action = "query",
		prop = "extracts",
		explaintext = "1",
		format = "json",
		redirects = "1",
		titles = title,
	})
	request(url, function(data, err)
		if not data then
			return cb(nil, err)
		end
		local pages = vim.tbl_get(data, "query", "pages") or {}
		local _, page = next(pages)
		if not page or page.missing ~= nil or type(page.extract) ~= "string" then
			return cb(nil, "not_found")
		end
		cb(page)
	end)
end

-- Async title search; cb(titles).
function M.search(prefix, lang, cb)
	request(search_url(prefix, lang), function(data)
		if type(data) ~= "table" or type(data[2]) ~= "table" then
			return cb({})
		end
		cb(data[2])
	end)
end

-- Blocking title search for command-line completion.
function M.search_sync(prefix, lang)
	local cmd = vim.list_extend(vim.deepcopy(CURL), { search_url(prefix, lang) })
	local ok, proc = pcall(vim.system, cmd, { text = true })
	if not ok then
		return {}
	end
	local out = proc:wait(3000)
	if out.code ~= 0 then
		return {}
	end
	local decoded, data = pcall(vim.json.decode, out.stdout)
	if not decoded or type(data) ~= "table" or type(data[2]) ~= "table" then
		return {}
	end
	return data[2]
end

return M
