-- GPL-3.0-or-later. Temporary radar search cue from a selected IRST bearing.
local Snapshot = dofile(LockOn_Options.script_path .. "Systems/IRST_Snapshot.lua")
local Link = dofile(LockOn_Options.script_path .. "Systems/Radar_Donor_Link.lua")
local M = {}
function M.new(get, put)
    local cue = { reader = Snapshot.new(get, "F22_IRST_"), until_time = -100, id = 0, epoch = 0,
        started = -100, request_id = -1, plan = {} }
    function cue:request(now, powered, busy)
        local status = not powered and 2 or busy and 3 or 0
        local packet = self.reader:read(now)
        local selected = packet.selected
        self.id = 0
        if status == 0 and packet.ready then
            for i = 1, #packet.contacts do
                local contact = packet.contacts[i]
                if contact.id == selected and now - contact.time <= Snapshot.cue_age then
                    self.id, self.epoch, self.until_time = contact.id, packet.epoch, now + 5
                    self.started = now
                    -- Donor requests occupy the even identifiers on the same scheduler.
                    self.request_id = (self.request_id + 2) % 16000000
                    status = 4
                    break
                end
            end
        end
        if status ~= 4 then
            self.until_time = now + 2
        end
        put("F22_IRST_RADAR_CUE_STATUS", status)
        return status == 4
    end
    function cue:apply(now, scan, powered)
        if now > self.until_time or now < self.until_time - 5 then
            self.until_time = -100
            put("F22_IRST_RADAR_CUE_STATUS", 0)
            return scan
        end
        if self.id == 0 then
            return scan
        end
        if not scan or not powered then
            self.until_time = -100
            put("F22_IRST_RADAR_CUE_STATUS", 0)
            return scan
        end
        local packet = self.reader:read(now)
        if packet.ready and packet.epoch == self.epoch then
            for i = 1, #packet.contacts do
                local contact = packet.contacts[i]
                local inside = math.abs(contact.az) <= math.rad(60) and math.abs(contact.el) <= math.rad(60)
                if contact.id == self.id and now - contact.time <= Snapshot.cue_age and inside then
                    if scan.cue_request and scan.cue_request > 0 then
                        put("F22_IRST_RADAR_CUE_STATUS", 3)
                        return scan
                    end
                    local plan = self.plan
                    for key in pairs(plan) do plan[key] = nil end
                    for key, value in pairs(scan) do plan[key] = value end
                    plan.rf_cued, plan.cue_request = true, self.request_id
                    plan.cue_az, plan.cue_el = contact.az, contact.el
                    plan.cue_half_az, plan.cue_half_el = math.rad(10), math.rad(10)
                    plan.cue_range = scan.range
                    local searched = get("F22_AESA_CUE_REQUEST") == self.request_id
                        and Link.fresh(now, get("F22_AESA_CUE_TIME"), 0.5)
                        and get("F22_AESA_CUE_TIME") > self.started
                    put("F22_IRST_RADAR_CUE_STATUS", searched and 1 or 4)
                    return plan
                end
            end
        end
        self.until_time = -100
        put("F22_IRST_RADAR_CUE_STATUS", 0)
        return scan
    end
    return cue
end
return M
