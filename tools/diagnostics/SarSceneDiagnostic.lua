-- GPL-3.0-or-later. Same-pass metadata proof; no imagery or SAR performance claim.
local M = {fields={"F22_SAR_SCENE_STATUS", "F22_SAR_SCENE_COUNT", "F22_SAR_SCENE_OBSERVED",
    "F22_SAR_SCENE_PAGE", "F22_AG_PHASE_STATUS", "F22_AG_PHASE_ENABLED", "F22_AG_VIDEO_READY"}, cases={}}
local function cleanup(ctx) ctx.scene_probe(false,0,0) end
local function cells(text)
    assert(type(text) == "string" and #text < 256, "invalid native page")
    local out = {}
    for value in text:gmatch("[^,]+") do
        assert(#out < 32, "page exceeds bound")
        out[#out+1] = value
    end
    return out
end
M.cases[1] = {
    id="radar.sar_scene_metadata", timeout=60,
    start=function(ctx)
        ctx.press(16,10736)
        ctx.press(5,11221); ctx.press(5,11201)
        ctx.press(14,10626); ctx.press(14,10609)
        ctx.press(14,10601); ctx.press(14,10617)
        ctx.data.index, ctx.data.part = 0, 0
        ctx.scene_probe(true,0,0)
    end,
    step=function(ctx,s)
        if s.F22_AG_PHASE_STATUS >= 4 or s.F22_SAR_SCENE_STATUS >= 3 then
            return "FAIL", "native_scene_status_" .. tostring(s.F22_SAR_SCENE_STATUS)
        end
        if ctx.data.stopping then
            if s.F22_AG_PHASE_ENABLED == 0 then return "PASS", "eight_paired_metadata_records_no_gpu_capture" end
            return
        end
        if s.F22_SAR_SCENE_COUNT <= ctx.data.index or s.F22_SAR_SCENE_PAGE == "" then return end
        local row = cells(s.F22_SAR_SCENE_PAGE)
        local index = tonumber(row[2])
        if index ~= ctx.data.index or row[1] ~= ({"g","r","m"})[ctx.data.part+1] then return end
        if ctx.data.part == 0 then
            assert(#row == 14, "incomplete geometry record")
            local seq, time = tonumber(row[4]), tonumber(row[5])
            assert(seq and time and seq > 0 and time >= 0, "invalid native frame clock")
            if ctx.data.sequence then
                assert(seq > ctx.data.sequence and time >= ctx.data.time, "repeated or reversed scene frame")
            end
            ctx.data.sequence, ctx.data.time = seq, time
            assert(tonumber(row[9]) >= 1 and tonumber(row[9]) <= 3, "invalid shadow coverage")
            assert(tonumber(row[13]) > 0 and tonumber(row[14]) >= 0, "missing owned camera transaction")
        elseif ctx.data.part == 1 then
            assert(#row == 9, "incomplete resource record")
            for i=3,9 do assert(row[i]:match("^[%da-f]+$") and row[i] ~= "0", "invalid resource identity") end
        else
            assert(#row == 18, "incomplete projection record")
            for i=3,18 do
                local v = tonumber(row[i])
                assert(v and v == v and math.abs(v) < math.huge, "nonfinite inverse matrix")
            end
        end
        ctx.data.part = ctx.data.part + 1
        if ctx.data.part == 3 then ctx.data.index, ctx.data.part = ctx.data.index+1, 0 end
        if ctx.data.index == 8 then cleanup(ctx); ctx.data.stopping = true
        else ctx.scene_probe(true,ctx.data.index,ctx.data.part) end
    end,
    cleanup=cleanup,
}
return M
