-- SPDX-License-Identifier: MIT
local R=dofile("lib/citadel_received.lua")
local Host=dofile("lib/bastion_host.lua")
local C=R.C
local M={}
local localCommands={
  {name="/bastion",help="Open the Bastion hub. /bastion tools | settings | commands selects a page."},
  {name="/citadel",help="Alias for /bastion. /cit also opens the same hub."},
  {name="/pmark",help="Use /pmark bar to show or hide the private icons. Click one to mark your target or drag it to move the bar. You can also use /pmark skull or /nameplates mark skull. Choose star, sun, moon, diamond, triangle, cross, skull or sword. Use /pmark clear on your target or /pmark clearall."},
  {name="/smark",help="Toggle the cyan shared bar with /smark bar. Click an icon or use /smark skull to share a mark as a leader or main assist. Raid roles take priority. Use /smark clear on your target or /smark clearall for all shared symbols."},
  {name="/targetmark",help="Use /targetmark skull to select the actor with your personal skull mark. Shared group and raid marks are separate."},
  {name="/follow",help="Follow your target. /follow on | off | distance <1-50>; /follow citadel on | off; /follow citadel cancel on | off.",tool="citadel_follow"},
  {name="/raidbars",help="Open the Unit Frame Manager. Use /raidbars on to show the overlay in a raid, /raidbars off to hide it and /raidbars status to check it.",tool="raidbars"},
  {name="/faction",help="Toggle faction standings. /faction <partial name> searches the complete faction catalog.",tool="faction"},
  {name="/outputfile faction",help="Export all fresh faction standings. Optional quoted filename: /outputfile faction \"My Factions\". Files go to the addon settings exports folder."},
  {name="/dzmanager",help="Open saved expeditions. /dzmanager add | remove | list [name] manages delegates; saved and resume preserve the server shortcuts.",tool="dz"},
  {name="/expeditionjournal",help="Open the Expedition Journal for encounter guides and expedition status.",tool="expeditionjournal"},
  {name="/ej",help="Alias for /expeditionjournal.",tool="expeditionjournal"},
  {name="/journal",help="Alias for /expeditionjournal.",tool="expeditionjournal"},
  {name="/petinv",help="Open the pet inventory window.",tool="petinventory"},
  {name="/petinventory",help="Toggle pet equipment. Drag a cursor item onto a slot; removable equipment returns to your cursor. /petgear is an alias.",tool="petinventory"},
  {name="/petgear",help="Alias for /petinventory.",tool="petinventory"},
  {name="/setstartcity",help="Open home city choices. /setstartcity [city ID] preselects a returned choice; review and confirm before using the grant.",tool="homecity"},
  {name="/gearratings",help="Open server item ratings and equipped/best-owned summaries.",tool="gear_score"},
  {name="/telegraphs",help="Open encounter appearance and previews. status | on | off | opacity <0-100> | color <role> <AARRGGBB> | reload | hello | clear | selftest | test <shape|all|palette>.",tool="telegraphs"},
  {name="/firefell",help="Show the current Firefell instance name, version and received context.",tool="firefell"},
  {name="/rightclicksell",help="on | off | toggle. Disabled by default; a merchant right-click sells the carried item's whole stack. Bags retain ordinary behavior."},
  {name="/hidecorpse",help="none | off | all | allbutgroup | npc | looted | always. Saves corpse visibility for this character on the updated Hailstone client. Aliases /hc, /hideco and /hidec take the same modes. /hcl selects looted, /hca selects all and /hcn shows corpses.",tool="settings"},
  {name="/twist",help="Queue song gems 1–12: /twist 1 2 3. once <gems> | hold <gem> | start | stop | clear | reset | quiet | delay <tenths> | adjust <ticks> | recast <tenths>. /twist help lists all controls."},
  {name="/sing",help="Hold one song gem. /sing 3 is the same as /twist hold 3."},
  {name="/stoptwist",help="Stop the current twist and song. /twist start resumes the retained queue."},
  {name="/fastcamp",help="Request a camp and accept Bastion's eligible offer. server | desktop selects the destination; cancel keeps the normal countdown; on | off changes the character preference. The server controls eligibility."},
  {name="/bastion maps",help="raid | mobs | merchants | players | corpses on | off. NPCs require trained Tracking and Citadel's range."},
  {name="/kinbound",help="Forward #kinbound to Bastion. Put the item on your cursor and follow the server's attunement confirmation."},
}
local catalog,query,staff,category,page,selected,arguments,prepared,message=nil,"",false,"All",1,nil,"",nil,""
local pageSize=16
local rows,serverCount={},0
function M.clearSelection()
  selected,arguments,prepared,message=nil,"",nil,""
end
function M.reset()
  if catalog then catalog=nil;rows={};serverCount=0 end
  query,staff,category,page="",false,"All",1
  M.clearSelection()
end
local function indexCommand(source,isLocal)
  local row={name=source.name,help=source.help,access=isLocal and "Player" or source.access,
    category=isLocal and "Addon" or source.category,shortcut=isLocal and "" or source.shortcut,
    tool=source.tool,local_command=isLocal}
  row.key=row.name:lower()
  row.search=table.concat({row.name,row.help or "",row.shortcut or "",row.access or "",row.category or ""}," "):lower()
  row.label=(isLocal and "" or "#")..row.name.."##command:"..row.name
  catalog[#catalog+1]=row
end
local function filter()
  local needle=query:lower()
  local count=0
  for _,row in ipairs(catalog)do
    if (staff or row.access=="Player") and (category=="All" or row.category==category)
        and (needle=="" or row.search:find(needle,1,true)) then
      count=count+1;rows[count]=row
    end
  end
  for i=#rows,count+1,-1 do rows[i]=nil end
  page=1
  M.clearSelection()
end
local function commandLine(row)return(row.local_command and row.name or"#"..row.name)..(arguments~=""and" "..arguments or"")end
local function validArguments(value)return #value<=768 and not value:find("[%z\1-\31\127]")end
function M.draw(p,frame)
  R.s=frame and frame.s or C.scale()
  local dirty=not catalog
  if not catalog then
    local result=p.commands and p.commands("catalog")
    if not result then C.note("The command catalog is unavailable.","warn");return end
    catalog={}
    for _,row in ipairs(result.commands or{})do indexCommand(row,false)end
    serverCount=#catalog
    for _,source in ipairs(localCommands)do indexCommand(source,true)end
    table.sort(catalog,function(a,b)return a.key<b.key end)
  end
  local oldQuery=query;query=ui.InputText("Search commands and help",query,128)
  local oldStaff=staff;staff=select(1,ui.Checkbox("Include staff commands",staff))
  local oldCategory=category
  if ui.BeginCombo("Command category",category)then
    for _,value in ipairs({"All","Addon","Bastion","Server"})do if ui.Selectable(value,category==value)then category=value end end
    ui.EndCombo()
  end
  if dirty or oldQuery~=query or oldStaff~=staff or oldCategory~=category then filter() end
  local pages=math.max(1,math.ceil(#rows/pageSize));page=math.max(1,math.min(page,pages))
  C.field("Command library",serverCount.." server  |  "..#localCommands.." addon  |  "..#rows.." matching  |  page "..page.." / "..pages)
  C.card("bastion-command-list",0,math.min(320*R.s,R.height_for(320,220,120)),function()
    R.table("bastion-commands",{{"Command",2},{"Access",1},{"Category",1}},function()
      for i=(page-1)*pageSize+1,math.min(page*pageSize,#rows)do
        local row=rows[i];ui.TableNextRow();R.cell()
        if ui.Selectable(row.label,selected==row)then M.clearSelection();selected=row end
        C.tooltip(row.help);R.cell();C.note(row.access or"Unknown",row.access=="Player"and"muted"or"warn")
        R.cell();C.note(row.category or"Server","muted")
      end
    end)
    if #rows==0 then C.note("No commands match these filters.","muted")end
  end)
  if C.button("Previous commands",0,false,page>1)then page=page-1 end
  ui.SameLine();if C.button("Next commands",0,false,page<pages)then page=page+1 end
  local row=selected
  if not row then prepared=nil;C.note("Select a command to read its complete help and prepare arguments.","muted");return end
  C.section(row.local_command and row.name or"#"..row.name,row.help)
  C.field("Required access",row.access or"Unknown",row.access=="Player"and"muted"or"warn")
  if row.shortcut and row.shortcut~=""then C.field("Shortcut",row.shortcut)end
  local oldArguments=arguments;arguments=ui.InputText("Command arguments",arguments,768)
  if oldArguments~=arguments then prepared=nil end
  local line=commandLine(row);C.note(line,"blue")
  if C.button("Copy command",0,false,ui.SetClipboardText~=nil)then ui.SetClipboardText(line)end
  if row.local_command then
    if row.tool and row.tool~=""then
      ui.SameLine()
      if C.button("Open command tool",0,true)then p.citadel("open",row.tool);Host.InvalidateVisibility()end
    end
    C.note("Copy this local command into chat, or open its tool.","muted")
  elseif prepared then
    if prepared.name~=row.name or prepared.arguments~=arguments then prepared=nil
    else
      R.review("Send "..line.."?","This runs the selected server command with the arguments shown above.",function()
        local result=p.commands("send",prepared.name,prepared.arguments)
        message=result and result.ok and"Command sent. Read the server response in chat."or"The command could not be sent."
        prepared=nil
      end,function()prepared=nil end,"Send command","Cancel command")
    end
  else
    ui.SameLine();if C.button("Prepare command",0,true,validArguments(arguments))then prepared={name=row.name,arguments=arguments}end
  end
  if not validArguments(arguments)then C.note("Arguments must fit on one line.","warn")end
  if message~=""then C.note(message,"muted")end
end
return M
