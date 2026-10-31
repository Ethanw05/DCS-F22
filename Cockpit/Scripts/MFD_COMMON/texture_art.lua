-- GPL-3.0-or-later. Reference mipmapped artwork; parameters stay with system owners.
local palette = dofile(LockOn_Options.script_path .. 'MFD_COMMON/radar_palette.lua')
local M = {}
local materials = {}
function M.material(asset, color)
    local key = asset .. '_' .. (color or 'white')
    if not materials[key] then
        local tint = asset == 'background' and {255,255,255,255} or palette.linear[color or 'white']
        materials[key] = MakeMaterial(LockOn_Options.script_path .. 'IndicationTextures/MFD/' .. asset .. '.dds', tint)
    end
    return materials[key]
end
function M.quad(asset, x, y, width, height, color)
    local e = CreateElement('ceTexPoly')
    e.material = M.material(asset, color)
    e.vertices = {{-width/2,height/2},{width/2,height/2},{width/2,-height/2},{-width/2,-height/2}}
    e.indices = {0,1,2,2,3,0}
    e.tex_coords = {{0,0},{1,0},{1,1},{0,1}}
    e.init_pos = {x,y,0}
    e.use_mipfilter = true
    e.additive_alpha = false
    return e
end
return M
