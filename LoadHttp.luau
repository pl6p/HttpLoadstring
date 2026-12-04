local HttpService = game:GetService("HttpService")
local mloadstring = require(script.Loadstring)

--usage:
--local loadhttp = require(path.to.LoadHttp)
--loadhttp("https://example.com/script.lua")
--loadhttp(url, env, { Debug = true, Refresh = true })
--
--settings (третий аргумент, всё необязательно):
--Debug(false)               - logs
--Cache(true)                  - cache compilied script?
--Refresh(false)             - orce download again and refresh cache
--MaxSizeMB(20)         -max script size in MB
--Retries(2)                   - how many retries if network error
--RetryDelay(0.5)          - pause between retries
--RequireHttps(true)    - ban http://

local DEFAULTS = {
	Debug = false,
	Cache = true,
	Refresh = false,
	MaxSizeMB = 20,
	Retries = 0,
	RetryDelay = 0.5,
	RequireHttps = true,
}
local cache = {}

local function formatSize(bytes)
	if bytes >= 1048576 then
		return string.format("%.2f MB", bytes / 1048576)
	elseif bytes >= 1024 then
		return string.format("%.2f KB", bytes / 1024)
	end
	return bytes .. " B"
end

local function fetch(url, retries, delay)
	local lastErr
	for attempt = 0, retries do
		local ok, result = pcall(HttpService.GetAsync, HttpService, url, false)
		if ok then
			return result
		end
		lastErr = result
		if attempt < retries then
			task.wait(delay * (attempt + 1))
		end
	end
	return nil, lastErr
end

local function run(entry, env, log)
	local startTime = os.clock()
	local ok, result = pcall(entry.func, env)
	if not ok then
		log("exec error: %s", tostring(result))
		return nil, result
	end
	log("executed in %.4f sec", os.clock() - startTime)
	return result
end

return function(url, env, opts)
	if type(url) ~= "string" or url == "" then
		error("LoadHttp: url must be a non-empty string", 2)
	end

	opts = opts or {}
	local function opt(key)
		local value = opts[key]
		if value == nil then
			return DEFAULTS[key]
		end
		return value
	end

	local debugEnabled = opt("Debug")
	local function log(fmt, ...)
		if debugEnabled then
			print("[LoadHttp] " .. string.format(fmt, ...))
		end
	end

	if opt("RequireHttps") and string.lower(string.sub(url, 1, 8)) ~= "https://" then
		return nil, "only https urls are allowed"
	end

	env = env or getfenv(2)

	local useCache = opt("Cache")
	local byEnv = cache[url]

	-- cache hit
	if useCache and not opt("Refresh") and byEnv then
		local entry = byEnv[env]
		if entry then
			log("cache hit (%s)", formatSize(entry.size))
			return run(entry, env, log)
		end
	end

	-- download
	local loadStart = os.clock()
	local source, fetchErr = fetch(url, opt("Retries"), opt("RetryDelay"))
	if not source then
		log("http error: %s", tostring(fetchErr))
		return nil, fetchErr
	end

	local size = #source
	if size == 0 then
		return nil, "empty response"
	end
	if size > opt("MaxSizeMB") * 1048576 then
		log("script too large (%s)", formatSize(size))
		return nil, "script too large"
	end
	log("downloaded %s in %.4f sec", formatSize(size), os.clock() - loadStart)

	-- compile
	local compileStart = os.clock()
	local compiled, compileErr = mloadstring(source, env)
	if not compiled then
		log("compile error: %s", tostring(compileErr))
		return nil, compileErr
	end
	log("compiled in %.4f sec", os.clock() - compileStart)

	local entry = { func = compiled, size = size }

	-- save to cache
	if useCache then
		if not byEnv then
			byEnv = setmetatable({}, { __mode = "k" })
			cache[url] = byEnv
		end
		byEnv[env] = entry
	end

	return run(entry, env, log)
end
