-- Optional RP1 field. Keep the underlying manager presets intact when switching back.
local M={}
local fields={"layout","sort","anchor","columns","width","height","gap",
 "roles","leader","classes","mine","empty","alert","threshold"}
local initial={layout="grid",sort="group",anchor="cl",columns=2,width=84,height=30,gap=1,
 roles=true,leader=true,classes=true,mine=true,empty=false,alert=true,threshold=40}
M.bounds={columns={1,12},width={56,180},height={20,58},gap={1,12},threshold={15,85}}
M.options={
 layout={"grid","groups","strip","row"},
 sort={"group","class","roles","name","health","roster"},
 anchor={"tl","cl","bl","tr","cr","br","off"},
 scenario={"mixed","healthy","check","split","solo"}}
M.labels={grid="Flat grid",groups="Group blocks",strip="Vertical strip",row="Horizontal strip",
 group="Group",class="Class",roles="Role",name="Name (A-Z)",health="Lowest health",roster="Roster order",
 tl="Top left",cl="Middle left",bl="Bottom left",tr="Top right",cr="Middle right",br="Bottom right",off="Off",
 mixed="Mixed health",healthy="All healthy",check="Ready check",split="Out of zone",solo="Ungrouped"}
function M.copy(t)
 local out={}
 for k,v in pairs(t or initial) do out[k]=v end
 return out
end
function M.encode(q)
 if not q then return "" end
 local t={}
 for i,k in ipairs(fields) do
  local v=q[k]
  t[i]=type(v)=="boolean" and (v and "1" or "0") or tostring(v)
 end
 return table.concat(t,",")
end
function M.decode(values)
 if #values~=#fields then return end
 local q={}
 for i,k in ipairs(fields) do
  local v=values[i]
  if M.bounds[k] then
   local num=math.tointeger(v)
   if not num or num<M.bounds[k][1] or num>M.bounds[k][2] then return end
   q[k]=num
  elseif M.options[k] then
   for _,option in ipairs(M.options[k]) do if option==v then q[k]=v end end
   if not q[k] then return end
  else
   if v~="1" and v~="0" then return end
   q[k]=v=="1"
  end
 end
 return q
end
function M.columns(q,n)
 if q.layout=="strip" then return 1 end
 if q.layout=="row" then return math.max(1,n) end
 return math.max(1,math.min(q.columns,n))
end
-- Pure sizing model shared by Fit, the editor and the full-size window.
function M.size(q,n)
 local block=q.layout=="groups"
 if q.empty then n=math.ceil(n/6)*6 end
 local units=block and math.ceil(n/6) or n
 local cols=M.columns(q,units)
 local rows=math.ceil(units/cols)
 local height=block and (21+math.min(6,n)*(q.height+q.gap)-q.gap) or q.height
 return cols*(q.width+q.gap)-q.gap,math.max(0,rows*(height+q.gap)-q.gap)
end
function M.fit(q,n,w,h)
 if q.layout=="strip" or q.layout=="row" then q.layout="grid" end
 local best,score
 local minWidth,minHeight,minGap=M.bounds.width[1],M.bounds.height[1],M.bounds.gap[1]
 for cols=1,math.min(n,12) do
  local a=M.copy(q)
  a.columns=cols
  local width,height=M.size(a,n)
  while width>w or height>h do
   local reduce=false
   if width>w and a.width>minWidth then a.width=a.width-1;reduce=true end
   if height>h and a.height>minHeight then a.height=a.height-1;reduce=true end
   if not reduce then
    if a.gap<=minGap then break end
    a.gap=a.gap-1
   end
   width,height=M.size(a,n)
  end
  local cost=math.max(1,width/w,height/h)*10000+(q.width-a.width)+(q.height-a.height)*2+(q.gap-a.gap)+math.abs(q.columns-cols)*.1
  if not score or cost<score then best,score=a,cost end
 end
 if best then q.width,q.height,q.gap,q.columns=best.width,best.height,best.gap,best.columns end
end
return M
