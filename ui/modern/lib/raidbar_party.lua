local M={}
local stock="GroupWindow"
local raidOverlay="Bastion raid bars###bastionraidbars"
local hideParty,drawFrame=false,nil

function M.update(hide)
 hide=hide==true
 if hide and not ui.WindowUp and ui.GetFrameCount then drawFrame=ui.GetFrameCount() end
 if hideParty==hide then return end
 hideParty=hide
 if ui.Invalidate then ui.Invalidate() end
end

function M.register(name)
 local windows=hs and hs.UI and hs.UI.windows
 if not (ui.base_window and ui.GetFrameCount and windows and windows.Shown and windows.ChildShown) then return false end
 ui.window(name,function()
  if hideParty then
   -- Recheck on every HUD paint while suppressed, including when the raid window stops drawing.
   local frame=ui.GetFrameCount()
   local active=ui.WindowUp and ui.WindowUp(raidOverlay,0) or (not ui.WindowUp and frame==drawFrame)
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
