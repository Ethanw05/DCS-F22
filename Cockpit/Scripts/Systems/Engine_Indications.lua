-- Sole producer of cockpit engine/circuit indications; never integrates physics.
local Data = dofile(LockOn_Options.script_path .. 'Systems/Engine_Data.lua')
local M = {}
local specifications = {
    {'rpm', 'RPM_', 'RPM', 1}, {'temperature', 'EGT_', 'EGT', 1},
    {'oil', 'OIL_', 'OIL', 1}, {'nozzle', '_NOZZLE_POS', 'NOZZLE', 1},
    {'flow', '_FF_VALUE', 'FLOW', 2.20462262 * 3600}, -- kg/s to lb/h
    {'hydraulic', '_HYD_VALUE', 'HYD', 1},
    {'thrust', '_THRUST_KLBF', 'THRUST', 0.00022480894387},
    {'thrust_percent', '_THRUST_PCT', 'THRUST_PERCENT', 1},
}

-- Retained mod display thresholds; these are not production engine limits.
-- Invalid (nil) values draw color 0 for every field.
local function rpm_color(value)
    if not value then return 0 end
    return value > 100 and 1 or .5
end
local function temperature_color(value)
    if not value or value < 730 then return 0 end
    return value < 850 and .5 or 1
end
local function oil_color(value)
    return value and value < 100 and 1 or 0
end
local function hydraulic_color(value)
    return value and value <= 1000 and 1 or 0
end
local colors = {rpm = rpm_color, temperature = temperature_color,
    oil = oil_color, hydraulic = hydraulic_color}

local function publish_field(field, value)
    local valid = value ~= nil
    field.valid:set(valid and 1 or 0)
    if field.color then
        local color = field.color_value(value)
        if field.last_color ~= color then field.color:set(color); field.last_color = color end
    end
    if not valid then return end
    local scaled = value * field.scale
    if field.last_value ~= scaled then field.number:set(scaled); field.last_value = scaled end
end

function M.new(get_handle)
    local reader, sides = Data.new(get_handle), {}
    for index, letter in ipairs({'L', 'R'}) do
        local fields = {}
        for field = 1, #specifications do
            local spec = specifications[field]
            local numeric = field <= 3 and (spec[2] .. letter) or (letter .. spec[2])
            local prefix = 'F22_ENGINE_' .. letter .. '_' .. spec[3]
            local item = {metric = spec[1], scale = spec[4],
                number = get_handle(numeric), last_value = 0,
                valid = get_handle(prefix .. '_VALID')}
            if field <= 3 or field == 6 then
                item.color_value = colors[spec[1]]
                item.color = get_handle(letter .. '_' .. (field == 6 and 'HYD' or spec[3]) .. '_COLOR')
            end
            item.number:set(0) -- Unavailable until its independent valid flag is committed.
            fields[field] = item
            publish_field(item, nil)
        end
        sides[index] = fields
    end
    local adapter = {reader = reader, readers = {reader.left, reader.right}, outputs = sides}
    function adapter:update()
        self.reader:update()
        for index = 1, 2 do
            local side = self.readers[index]
            for field = 1, #specifications do
                local item = self.outputs[index][field]
                publish_field(item, side[item.metric])
            end
        end
    end
    return adapter
end
return M
