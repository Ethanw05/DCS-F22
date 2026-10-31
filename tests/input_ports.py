"""Input-profile host exports; executes profile builders and cleanup unchanged."""
from host import Host, ROOT


def input_host():
    h = Host()
    h.execute('''
function load_profile(path, source)
 local next_id=20000
 local env={folder=path, _=function(s)return s end,
  external_profile=function()return {keyCommands={},axisCommands={}}end,
  ignore_features=function()end,
  join=function(a,b)for _,v in ipairs(b)do a[#a+1]=v end end}
 setmetatable(env,{__index=function(t,k)
  if k:match('^iCommand') then next_id=next_id+1;rawset(t,k,next_id);return next_id end
  return _G[k]
 end})
 local f=source and assert(loadstring(source)) or assert(loadfile(path..'default.lua'))
 setfenv(f,env)
 return f()
end
function key_hash(row)
 return 'd'..tostring(row.down)..'p'..tostring(row.pressed)..'u'..tostring(row.up)
  ..'cd'..tostring(row.cockpit_device_id)..'vd'..tostring(row.value_down)
  ..'vp'..tostring(row.value_pressed)..'vu'..tostring(row.value_up)
end
''')
    return h


def profile(h, kind, source=None):
    return h.env.load_profile((ROOT/'Input/F-22A'/kind).as_posix()+'/', source)
