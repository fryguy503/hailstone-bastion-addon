-- Run against each pack's real Quick setup helpers under the existing UI host.
return function(check)
 local Style=dofile("lib/raidbar_quick_style.lua")
 local Config=dofile("lib/raidbar_quick_config.lua")
 local q=Config.copy()
 local row={group=12,class_id=1,flags=0}
 local tile={row=row,quick=q,mine=true,paint={name=string.rep("Élodie",5)}}
 local original=ui
 ui=setmetatable({},{__index=original})
 local left,top=25,40
 local right,bottom,draw,measures
 local function inside(x,y)
  check(x>=left-.01 and x<=right+.01 and y>=top-.01 and y<=bottom+.01,"Quick card paint escaped its bounds")
 end
 local function box(x,y,r,b)
  inside(x,y);inside(r,b)
  check(x<=r and y<=b,"Quick card rectangle inverted")
 end
 ui.DrawLine=box
 ui.DrawRect=function(x,y,r,b,red,green,blue)
  box(x,y,r,b)
  draw.border={red,green,blue}
 end
 ui.DrawRectFilled=function(x,y,r,b,red,green,blue)
  box(x,y,r,b)
  if red==.19 and green==.24 and blue==.27 or draw.track and y==draw.track.y and b==draw.track.b then
   if not draw.track then draw.track={x=x,r=r,y=y,b=b} else draw.fill={red,green,blue} end
  end
 end
 ui.DrawTriangleFilled=function(x,y,x2,y2,x3,y3)
  inside(x,y);inside(x2,y2);inside(x3,y3)
  draw.triangles=draw.triangles+1
 end
 measures=0
 ui.CalcTextSize=function(value)
  measures=measures+1
  return assert(utf8.len(value),"Truncated inside a UTF-8 character")*7,14
 end
 ui.DrawText=function(x,y,r,g,b,_,value,size)
  local w=utf8.len(value)*size/2
  inside(x,y);inside(x+w,y+size)
  local text={x=x,r=x+w,cy=y+size/2,y=y,b=y+size,value=value,ink={r,g,b}}
  if value=="12" or value=="-" then draw.group=text
  elseif not draw.name then draw.name=text
  else draw.readout=text end
 end
 local function render(hp,scale,lane,role,target,vote)
  scale=scale or 1
  right,bottom=left+q.width*scale,top+q.height*scale
  draw={scale=scale,triangles=0}
  Style.beginPaint()
  Style.draw(tile,left,top,q.width*scale,q.height*scale,scale,hp,hp.."%",role,false,target,(lane or 0)*scale,vote)
  check(draw.name and draw.track and draw.readout,"Missing quick card details")
  check(draw.name.x>=draw.track.x-.01 and draw.name.r<=draw.track.r+.01,"Name did not fit its health bar")
  check(draw.readout.x>=draw.track.x-.01 and draw.readout.r<=draw.track.r+.01,"Health text escaped the bar")
  return draw
 end
 for _,scale in ipairs({2/3,1,1.5}) do
  for _,anchor in ipairs(Config.options.anchor) do
   q.anchor=anchor
   local member=render(100,scale,19,1)
   check(member.name.value:sub(-3)=="..." and member.readout.value=="100%","Narrow card lost its name or percent")
   check(member.track.r<=right-19*scale,"Ready check covered the bar")
   local digit=member.group
   check((digit~=nil)==(anchor~="off"),"Wrong group digit visibility")
   if digit then
    local side=digit.r<=member.track.x and "l" or digit.x>=member.track.r and "r" or ""
    local cy=(digit.cy-top)/(bottom-top)
    local edge=cy<.4 and "t" or cy>.6 and "b" or "c"
    check(edge..side==anchor and digit.r<=right-19*scale,"Group 12 overlaps the name, gauge or ready check")
   end
   local before=measures
   render(100,scale,19,1)
   check(measures==before,"Unchanged quick card measured text twice")
  end
 end
 for _,size in ipairs({{56,20},{56,30},{84,20},{71,25},{72,26}}) do
  q.width,q.height=size[1],size[2]
  for _,scale in ipairs({2/3,1,1.5}) do
   for _,anchor in ipairs(Config.options.anchor) do
    q.anchor=anchor
    for _,lane in ipairs({0,q.width<72 and 13 or 19}) do
     local card=render(100,scale,lane,1)
     check(card.name.value~="" and card.name.b<=card.track.y+.01,"Compact name and health gauge overlap")
     check(card.readout.value=="100%" and card.readout.y>=card.track.y-.01 and card.readout.b<=card.track.b+.01,
      "Compact health readout clipped")
     if card.group then
      check(card.group.value=="12" and (card.group.r<=card.track.x or card.group.x>=card.track.r)
       and card.group.r<=right-lane*scale,"Compact group number crossed the gauge or ready indicator")
     end
    end
   end
  end
 end
 q.width,q.height=84,30
 q.anchor="cl"
 local healthy=render(100,1,0,1)
 check(healthy.triangles>0 and healthy.fill[2]>healthy.fill[1],"Missing shield or healthy fill")
 check(healthy.border[3]>healthy.border[1],"Missing own-group tint")
 row.pet=1
 local pet=render(100,1,0,1)
 check(not pet.group and pet.triangles==0,"Pet inherited the owner's shield or group number")
 row.pet=0
 local low=render(39)
 check(low.fill[1]>low.fill[2] and low.border[1]>low.border[3],"Low-health warning missing")
 local hurt=render(40)
 check(hurt.border[3]==healthy.border[3] and hurt.fill[1]>hurt.fill[2],"Low-health threshold is not exclusive")
 local target=render(39,1,0,3,true)
 check(target.border[2]>low.border[2] and target.fill[1]==low.fill[1],"Selection masked low health")
 check(target.triangles==0,"DPS received a leader crown")
 row.flags=1
 check(render(100).triangles>0,"Missing raid leader crown")
 q.leader,q.roles,q.classes,q.mine,q.alert=false,false,false,false,false
 local plain=render(10,1,0,1)
 check(plain.triangles==0 and plain.fill[1]==healthy.fill[1] and plain.border[3]~=healthy.border[3],
  "Disabled icons, low health or own-group highlights still active")
 check(plain.name.ink[1]~=healthy.name.ink[1],"Class name color toggle ignored")
 row.group,row.in_zone=0,0
 local away=render(127)
 check(away.group.value=="-" and away.readout.value=="Out of zone" and not away.fill,"Wrong unavailable or ungrouped display")
 check(render(100,1,0,nil,false,"no_response").readout.value=="Waiting","Sample vote replaced by a health percentage")
 ui=original
end
