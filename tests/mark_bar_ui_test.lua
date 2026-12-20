-- SPDX-License-Identifier: MIT
local root = arg[1]
local names = {"star","sun","moon","diamond","triangle","cross","skull","sword"}
local personal, shared = "##BastionPersonalMarks", "##BastionSharedMarks"
local private, group, raid = 1 << 15, 1 << 16, 2 << 16

for _, pack in ipairs({"modern", "gamepad"}) do
  local render, active, slot, down, release, dragging, hover, tooltip, click
  local frame, flags, reads, artwork, calls = 0, 0, 0, 0, 0
  local screen = {width=1024, height=768, uiScale=1}
  local pos, nextX, nextY, w, h, mx, my = {}, nil, nil, 0, 0, 0, 0
  local count, painted, styles = 0, 0, 0
  local function paint() painted = painted + 1 end
  local ui = {
    WindowFlags={NoDecoration=1,NoBackground=2,NoMove=4,NoScrollWithMouse=8,NoFocusOnAppearing=16},
    Cond={Always=1,FirstUseEver=2}, Mouse={Left=0}, ButtonFlags={EnableNav=1},
    StyleVar={WindowPadding=1,WindowMinSize=2},
    window=function(_, fn) render=fn end,
    GetFrameCount=function() return frame end,
    GetIO=function() return screen end,
    FindWindowRect=function(id) if pos[id] then return pos[id].x, pos[id].y end end,
    SetNextWindowPos=function(x,y) nextX,nextY=x,y end,
    SetNextWindowSize=function(width,height) w,h=width,height end,
    PushStyleVar=function() styles=styles+1 end,
    PopStyleVar=function(n) styles=styles-n end,
    Begin=function(id,open,bits)
      assert(open==nil and bits==31 and styles==2 and not active)
      if nextX then pos[id]={x=nextX,y=nextY} end
      nextX,nextY,active=nil,nil,id
      return true
    end,
    End=function() active=nil end,
    GetWindowPos=function() return pos[active].x,pos[active].y end,
    SetCursorPos=function(x,y) assert(x==count%8*h and y==0) end,
    InvisibleButton=function(name,width,height,nav)
      assert(width==height and height==h and name==names[count%8+1] and nav==1)
      count=count+1
      slot=active..name
      return slot==release
    end,
    GetMousePos=function() return mx,my end,
    IsItemActive=function() return slot==down end,
    IsItemHovered=function() return slot==hover end,
    IsMouseClicked=function() return not dragging end,
    IsMouseDown=function() return down~=nil end,
    IsMouseDragging=function() return dragging end,
    SetTooltip=function(text) tooltip=text end,
    DrawCircleFilled=paint, DrawLine=paint, DrawRectFilled=paint, DrawTriangleFilled=paint
  }
  local plugin = {
    ui_visibility=function() reads=reads+1; return flags end,
    mark_bar=function(action,scope)
      if action=="icons" then
        artwork=artwork+1
        local icons={}
        for i,name in ipairs(names) do
          icons[i]={name=name,shapes={{color=0x123456,x=0,y=-16,radius=14}}}
        end
        return {icons=icons}
      end
      calls=calls+1
      click=scope.." "..action
    end
  }
  local env=setmetatable({ui=ui,hs={Plugin=function() return plugin end}}, {__index=_G})
  env.dofile=function(path) return assert(loadfile(root.."/ui/"..pack.."/"..path,"t",env))() end
  env.dofile("mark_bar.lua")
  local function draw(visible,buttons)
    frame,flags,count,painted,tooltip,click=frame+1,visible,0,0,nil,nil
    render()
    assert(not active and styles==0 and count==buttons and painted>=buttons)
    assert(reads==frame and artwork<=1)
    release=nil
  end
  draw(0,0)
  assert(artwork==0 and calls==0)
  draw(private|group,16)
  assert(w==192 and h==24 and pos[shared].y>=pos[personal].y+h)
  for _,name in ipairs(names) do
    release=personal..name
    draw(private,8)
    assert(click=="personal "..name)
  end
  hover=shared.."moon"
  draw(group,8)
  assert(tooltip:find("group") and not click)
  hover,release=nil,shared.."skull"
  draw(raid,8)
  assert(click=="raid skull")
  local previous=calls
  local x,y=pos[shared].x,pos[shared].y
  down=personal.."star"
  draw(private|group,16)
  mx,my,dragging=2000,2000,true
  draw(private|group,16)
  down,release,dragging=nil,down,false
  draw(private|group,16)
  assert(pos[personal].x==screen.width-w and pos[personal].y==screen.height-h)
  assert(pos[shared].x==x and pos[shared].y==y and calls==previous)
  down=shared.."sun"
  draw(group,8)
  down,release=nil,down
  draw(raid,8)
  assert(calls==previous, "a group click became a raid request")
  down=shared.."sun"
  draw(raid,8)
  mx,my,down,release=1800,1900,nil,down
  draw(raid,8)
  assert(calls==previous and pos[shared].x==x-200, "quick drag set a shared mark")
  draw(0,0)
  screen.width,screen.height,screen.uiScale=800,600,1.5
  draw(private,8)
  assert(w==288 and h==36 and pos[personal].x+w<=800 and pos[personal].y+h<=600)
  assert(artwork==1 and calls==previous)
end
print("Mark bars passed for Modern and Gamepad")
