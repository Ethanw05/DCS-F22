-- GPL-3.0-or-later. Cache display rows; input actions still build fresh rows.
local M = {}
local live_pages = { PP = true, STPT = true, HUD = true, DVR = true, ['LANDING CONDITIONS']=true }
local maximum_inputs = 64

function M.new(get)
    local state = { keys = {}, values = {}, seen = {} }
    local function observed(key)
        local value = get(key)
        if not state.seen[key] then
            if #state.keys == maximum_inputs then
                state.overflow = true
                return value
            end
            state.keys[#state.keys + 1] = key
            state.seen[key] = true
        end
        state.values[key] = value
        return value
    end
    function state:rows(owner)
        local page = owner.page
        -- COM validity also depends on the model clock. STPT has a mutable draft;
        -- HUD/DVR set status text when their rows are built.
        if live_pages[page] or page:sub(1, 3) == "COM" then
            self.page = nil
            self.cached = nil
            return owner:rows()
        end
        local changed = self.page ~= page or not self.cached or self.overflow
        if not changed then
            for i = 1, #self.keys do
                local key = self.keys[i]
                if get(key) ~= self.values[key] then
                    changed = true
                    break
                end
            end
        end
        if changed then
            for i = #self.keys, 1, -1 do
                local key = self.keys[i]
                self.values[key], self.seen[key], self.keys[i] = nil, nil, nil
            end
            self.overflow = false
            self.cached = owner:rows(observed)
            self.page = page
        end
        return self.cached
    end
    return state
end
return M
