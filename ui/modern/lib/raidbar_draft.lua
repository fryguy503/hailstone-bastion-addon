-- The manager owns the lifetime of a draft. Live actions never go through the staged settings.
local M={}
local draft
local function copy(values)
 local result={}
 for k,v in pairs(values) do result[k]=v end
 return result
end

local function fields(d,restore)
 local lines={}
 for key,value in pairs(d.draft) do
  if value~=d.base[key] then
   lines[#lines+1]=key.."="..tostring(restore and d.base[key] or value)
  end
 end
 table.sort(lines)
 return table.concat(lines,"\n")
end

function M.create(Profiles,Panel,Frame)
 local function reset()
  draft=nil
  Panel.message,Panel.prioritySource,Panel.priority="","",""
  Profiles.resetDesign()
 end
 local function read(serial,p,state,config,revision,scale)
  if not draft or draft.serial~=serial then reset() end
  if draft and draft.liveRevision~=revision and not draft.changed then reset() end
  if not draft then
   local source=state.preferences or state.settings
   draft={serial=serial,live=p,staged=true,draft=copy(source),base=copy(source),
    config=config,revision=revision,liveRevision=revision,version=0}
   local d=draft
   d.raidbars=function(action,key,value,...)
    if action~="set" then return p.raidbars(action,key,value,...) end
    if key=="manage" then return p.raidbars(action,key,value) end
    if type(value)=="string" and value:find("[\r\n]") then return {ok=0,error="Enter one line."} end
    d.draft[key]=value
    d.version=d.version+1
    d.changed=true
    return {ok=1}
   end
  end
  draft.scale=scale
  return draft
 end
 local function profile(d)
  if d.config then return Profiles.designProfile(d.config,d.revision,d.scale) end
 end
 local function action(_,_,_,ctx)
  if not draft or draft.serial~=ctx.serial or ctx.action=="discard" then
   if draft then reset() end
   return ctx.action~="status"
  end
  local d=draft
  local _,encoded=profile(d)
  if ctx.action=="status" then
   d.changed=encoded~=nil or fields(d,false)~=""
   return d.changed
  end
  local undo=ctx.action=="rollback"
  if not undo and ctx.action~="apply" then return false,"Unknown draft operation." end
  local p,flags=Frame.status(true)
  -- Plugin lookups return fresh tables across frames. The owner tag stays stable.
  if not p or p.owner~=d.live.owner or flags&1==0 or flags>>4~=d.liveRevision then
   return false,"Raid preferences changed. Discard this draft and try again."
  end
  local changes=fields(d,undo)
  local result
  if encoded then
   if not undo then d.previous=p.raidbars("presentation") end
   result=p.raidbars("apply",d.liveRevision,changes,undo and d.previous or encoded)
  else result=p.raidbars("apply",d.liveRevision,changes) end
  if not result or result.ok~=1 then
   return false,result and result.error or "Could not save raid preferences."
  end
  -- Keep the editor's source revision fixed so rollback and retry retain the staged layout.
  d.liveRevision=result.revision
  Frame.invalidate()
  return true
 end
 return read,action,profile
end

return M
