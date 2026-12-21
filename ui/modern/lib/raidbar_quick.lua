-- Inline controls only. The profile editor owns the draft and its save lifecycle.
local M={}
local function field(title,scale)
 local x=ui.GetCursorScreenPos()
 ui.Text(title)
 ui.SameLine()
 local _,y=ui.GetCursorScreenPos()
 ui.SetCursorScreenPos(x+107*scale,y)
 ui.SetNextItemWidth(-1)
end

local function choose(config,q,key,title,scale,edited)
 field(title,scale)
 if ui.BeginCombo("##rq:"..key,config.labels[q[key]]) then
  for _,value in ipairs(config.options[key]) do
   if ui.Selectable(config.labels[value].."##rq:"..key,q[key]==value) then
    q[key]=value
    edited()
   end
  end
  ui.EndCombo()
 end
end

local function slider(config,q,key,title,scale,edited)
 field(title,scale)
 local range=config.bounds[key]
 local value,changed=ui.SliderInt("##rq:"..key,q[key],range[1],range[2])
 if changed then q[key]=value;edited() end
end

local function toggle(q,key,title,edited)
 local value,changed=ui.Checkbox(title.."##rq:"..key,q[key])
 if changed then q[key]=value;edited() end
end

function M.enable(config,draft,edited)
 local enabled,changed=ui.Checkbox("Use Quick layout##rq:active",draft.quick~=nil)
 if changed then
  draft.quick=enabled and config.copy() or nil
  edited()
 end
 return draft.quick
end

function M.layout(config,q,scale,count,edited)
 choose(config,q,"layout","Layout",scale,edited)
 choose(config,q,"sort",q.layout=="groups" and "Within group" or "Sort by",scale,edited)
 choose(config,q,"anchor","Group number",scale,edited)
 ui.Separator()
 if q.layout=="groups" or q.layout=="grid" then
  slider(config,q,"columns","Columns",scale,edited)
 end
 slider(config,q,"width","Width",scale,edited)
 slider(config,q,"height","Height",scale,edited)
 slider(config,q,"gap","Gap",scale,edited)
 if ui.Button("Fit to screen##rq") then
  local io=ui.GetIO()
  local factor=io.uiScale or scale
  config.fit(q,count,math.max(1,io.width/factor-24),math.max(1,io.height/factor-57))
  edited()
 end
 toggle(q,"empty","Reserve empty group slots",edited)
end

function M.indicators(config,q,scale,edited)
 toggle(q,"roles","Tank and healer icons",edited)
 toggle(q,"leader","Raid leader crown",edited)
 toggle(q,"classes","Class-colored names",edited)
 toggle(q,"mine","Highlight my group",edited)
 toggle(q,"alert","Highlight low health",edited)
 if q.alert then slider(config,q,"threshold","Low HP %",scale,edited) end
end

function M.anchor(config,q,scale,edited)
 choose(config,q,"anchor","Group number",scale,edited)
end
return M
