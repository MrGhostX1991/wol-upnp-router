#!/usr/bin/lua
-- wol.lua: send Wake-on-LAN magic packet
-- usage: lua wol.lua <MAC>
local socket = require("socket")

local mac = arg[1] or ""
mac = mac:gsub("[^%x]", "")
if #mac ~= 12 then
    print("ERR:bad mac")
    os.exit(1)
end

local parts = {}
for i = 1, 12, 2 do
    parts[#parts + 1] = string.char(tonumber(mac:sub(i, i + 1), 16))
end
local mac_bin = table.concat(parts)
local packet = string.rep("\255", 6) .. string.rep(mac_bin, 16)

local ok = false
local udp = socket.udp()
udp:setoption("broadcast", true)
local targets = { "__LAN_BROADCAST__", "255.255.255.255" }
for _, ip in ipairs(targets) do
    udp:setsockname("*", 0)
    local r = udp:sendto(packet, ip, 9)
    if r then ok = true end
    local r2 = udp:sendto(packet, ip, 7)
    if r2 then ok = true end
end
udp:close()
if ok then
    print("OK")
else
    print("ERR:send failed")
    os.exit(1)
end
