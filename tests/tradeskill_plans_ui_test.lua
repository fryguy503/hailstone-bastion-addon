-- SPDX-License-Identifier: MIT
local root=ADDON_ROOT or (arg and arg[1]) or "."
local setup=assert(loadfile(root.."/tests/received_tools_ui_harness.lua"))()
local checks=0
local function check(ok,why) checks=checks+1;assert(ok,why) end
for _,pack in ipairs({"modern","gamepad"}) do
  local draw,shown,available,revision=nil,false,true,1
  local visibility,states,refreshes=0,0,0
  local disabled,click,tracker=false,nil,false
  local scope,owner="first","first"
  local pinned=false
  local plan={id="plan",name="First account",quantity=1,revision="1",materials={},combines={}}
  local plugin={
    ui_visibility=function() return (shown and 3 or 1)<<10 end,
    tradeskill_plans=function(op)
      if op=="visibility" then
        visibility=visibility+1
        return {scope=scope,shown=shown,active=true,pending=false,revision=tostring(revision)}
      elseif op=="state" then
        states=states+1
        return {available=available,pending=false,fresh=available,plans={},queued=not available,
                plan=scope==owner and plan or nil,pinned_plan=pinned and scope==owner and plan or nil}
      elseif op=="close" then shown=false
      elseif op=="refresh" then refreshes=refreshes+1
      elseif op=="pin" then pinned=true
      else error("Unexpected operation "..op) end
      revision=revision+1
      return {accepted=true}
    end
  }
  BASTION_FRAME_PLUGIN=nil
  ui={window=function(_,cb)draw=cb end,
      Begin=function(title)
        if title:find("bastion-tradeskill-tracker",1,true) then tracker=true end
        return true,true
      end,
      End=function()end,BeginChild=function()return true end,EndChild=function()end,SameLine=function()end,
      Button=function(label)return label==click and not disabled end,
      SetNextWindowSizeConstraints=function()end,SetNextWindowCollapsed=function()end}
  eq={Plugin=function()return plugin end}
  local h=setup(root,pack,ui,eq,check)
  ui.TableColumnFlags={WidthStretch=1,WidthFixed=2}
  ui.BeginDisabled=function(value)disabled=value end
  ui.EndDisabled=function()disabled=false end
  dofile(root.."/ui/"..pack.."/tradeskill_plans.lua")
  local function frame(button)
    click,tracker=button,false
    h.advance();draw();h.balanced()
  end
  for _=1,120 do frame()end
  check(visibility==0 and states==0,"hidden planner polled native state")
  shown=true;frame()
  check(visibility==1 and states==1,"planner missed first open")
  available=false;revision=revision+1;frame("Refresh")
  check(refreshes==1 and not tracker,"retained scope disabled reconnect with queued edit")
  h.close=true;frame()
  check(not shown,"close not forwarded")
  visibility,states=0,0
  for _=1,120 do frame()end
  check(visibility==0 and states==0,"closed planner kept polling scope")
  shown,available=true,true
  frame("Pin tracker")
  check(pinned and tracker,"pin did not show")
  shown=false;scope="";revision=revision+1;frame()
  check(not tracker,"pin visible without owner confirmation")
  scope=owner;revision=revision+1;frame()
  check(tracker,"same account did not restore pinned overlay")
  scope="second";revision=revision+1;frame()
  check(not tracker,"old pin leaked to another account")
  h.finish()
end
print("Tradeskill plans UI PASS "..checks.." checks")
