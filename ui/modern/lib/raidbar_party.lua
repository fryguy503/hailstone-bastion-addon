local M={}
local stock="GroupWindow"
local fallbackName="Bastion raid bars###bastionraidbars"
local owner
local hideParty,drawFrame=false,nil

function M.update(hide,name)
 hide=hide==true
 name=hide and (name or fallbackName) or nil
 if hide and not ui.WindowUp and ui.GetFrameCount then drawFrame=ui.GetFrameCount() end
 if hideParty==hide and owner==name then return end
 hideParty,owner=hide,name
 if ui.Invalidate then ui.Invalidate() end
end

function M.register(name)
 local windows=hs and hs.UI and hs.UI.windows
 if not (ui.base_window and (ui.WindowUp or ui.GetFrameCount) and windows and windows.Shown and windows.ChildShown) then return false end
 ui.window(name,function()
  if hideParty then
   -- WindowUp includes kept HUD frames. Only old hosts need a frame stamp.
   local active=ui.WindowUp and ui.WindowUp(owner,0) or (not ui.WindowUp and ui.GetFrameCount()==drawFrame)
   if active and windows.ChildShown(stock,"FollowButton")~=true then
    windows.Shown(stock) -- Claim the fallback without changing the stock window's open state.
    return
   end
  end
  return ui.base_window()
 end)
 return true
end

return M
