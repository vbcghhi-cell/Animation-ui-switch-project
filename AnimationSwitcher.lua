--[[
	ANIMATION SWITCHER UI  (LocalScript)
	------------------------------------------------------------------
	ติดตั้งใน Roblox Studio : StarterPlayer > StarterPlayerScripts > Insert Object > LocalScript
	          แล้ววางโค้ดทั้งไฟล์นี้ลงไป (ไม่ต้องใช้ ModuleScript / RemoteEvent)
	ใช้กับ Executor (เช่น Delta) : คัดลอกทั้งไฟล์ไปวางในแท็บสคริปต์ของ Executor แล้วกด Execute
	          - กด Execute ซ้ำได้ ระบบจะลบ UI เก่าและคืนท่าเดิมก่อนสร้างใหม่ ไม่ซ้อนกัน
	          - ถ้า Executor รองรับ writefile/readfile ชุดที่ Import จะถูกบันทึกเป็นไฟล์
	            AnimationSwitcher_Data.json และโหลดกลับให้อัตโนมัติ

	ใช้งาน  : ปุ่มลอยมุมซ้ายบน (ใต้โลโก้ Roblox)
	          ปุ่มเมนู        = เปิด/ปิดหน้าต่าง Animation Manager
	          ปุ่มสีแดง/ฟ้า   = Quick Switch สลับ Slot 1 <-> Slot 2 ทันที

	โครงสร้างไฟล์ (แยกส่วนชัดเจน แก้ทีละส่วนได้):
	  1. CONFIG / STRINGS   สี ขนาด ตำแหน่งปุ่ม และข้อความทั้งหมด
	  2. UTILS              Signal, Tween, ตัวช่วยสร้าง UI
	  3. STORE              ข้อมูลชุด Animation + Slot 1/2 (ไม่รู้จัก UI และ Animation)
	  4. IMPORTER           ตรวจสอบ JSON ก่อน Import / แปลงกลับเป็น JSON ตอนแก้ไข
	  5. ANIMATION SYSTEM   เปลี่ยน Animation ของตัวละคร (ไม่รู้จัก UI)
	  6. UI                 ปุ่มลอย + หน้าต่าง (อ่าน/เขียนข้อมูลผ่าน Store เท่านั้น)
	  7. MAIN               เชื่อมทุกส่วนเข้าด้วยกัน
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService") -- ใช้แค่ JSONDecode (ไม่มีการยิง HTTP หรือโหลดโค้ดจากภายนอก)

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

--====================================================================--
-- 1. CONFIG / STRINGS
--====================================================================--

local CONFIG = {
	GuiName = "AnimationSwitcherUI",
	DisplayOrder = 50,
	UseHiddenUi = true, -- Executor: วาง UI ใน gethui() (ถ้า UI ไม่โผล่ ให้เปลี่ยนเป็น false)

	ButtonSize = 42, -- ขนาดปุ่มลอย (px)
	ButtonGap = 10, -- ระยะห่างระหว่างปุ่ม
	ButtonOffset = Vector2.new(12, 8), -- ตำแหน่งจากมุมซ้ายบน (นับจากใต้ Topbar ของ Roblox)

	MaxSetNameLength = 32,

	-- หมวด Animation ที่รองรับ ตรงกับโฟลเดอร์ในสคริปต์ Animate ของตัวละคร
	Categories = { "idle", "walk", "run", "jump", "fall", "climb", "swim", "swimidle" },

	Colors = {
		Slot1 = Color3.fromRGB(255, 72, 88), -- แดง = Slot 1
		Slot2 = Color3.fromRGB(64, 148, 255), -- ฟ้า = Slot 2
		Window = Color3.fromRGB(14, 16, 24),
		WindowTop = Color3.fromRGB(30, 34, 48),
		Panel = Color3.fromRGB(36, 40, 56),
		Text = Color3.fromRGB(244, 246, 252),
		SubText = Color3.fromRGB(150, 158, 182),
		Danger = Color3.fromRGB(255, 84, 98),
		Success = Color3.fromRGB(64, 214, 140),
		White = Color3.fromRGB(255, 255, 255),
		Black = Color3.fromRGB(0, 0, 0),
	},
}

local C = CONFIG.Colors

-- รองรับการรันซ้ำ (เช่น กด Execute หลายครั้งใน Executor): เก็บกวาดของรอบก่อนทุกครั้ง
local ENV = (type(getgenv) == "function" and getgenv()) or _G
if type(ENV.__AnimSwitcherCleanup) == "function" then
	pcall(ENV.__AnimSwitcherCleanup)
end

local Janitor = { items = {} }

function Janitor.Add(item)
	table.insert(Janitor.items, item)
	return item
end

function Janitor.Clean()
	for _, item in ipairs(Janitor.items) do
		pcall(function()
			if typeof(item) == "RBXScriptConnection" then
				item:Disconnect()
			elseif typeof(item) == "Instance" then
				item:Destroy()
			end
		end)
	end
	Janitor.items = {}
end

-- ที่วาง ScreenGui: ถ้ามี gethui() (Executor) ใช้ที่นั่น ไม่งั้นใช้ PlayerGui
local function getUiParent()
	if CONFIG.UseHiddenUi and type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and typeof(hui) == "Instance" then
			return hui
		end
	end
	return PlayerGui
end

local STR = {
	slotEmpty = "ยังว่าง",
	slotHint = "เลือกชุดจากรายการด้านล่าง",
	toastSlotEmpty = "Slot %d ยังว่าง เปิดเมนูแล้วเลือกชุด Animation ก่อน",
	toastSwitched = "Slot %d: %s",
	emptyLibrary = "ยังไม่มีชุด Animation\nกด Import แล้ววาง JSON ชุดแรกของคุณ",
	summary = "%d หมวด, %d animation",
	namePlaceholderImport = "เว้นว่างเพื่อใช้ชื่อจาก JSON",
	namePlaceholderEdit = "ชื่อชุด",
	jsonPlaceholder = "วาง JSON ของ Animation Set ที่นี่",
	assignLabel = "ใส่ลง Slot หลังนำเข้า",
	imported = "นำเข้า %d ชุดแล้ว",
	importedSkipped = "นำเข้า %d ชุดแล้ว ข้ามหมวดที่ไม่รองรับ: %s",
	saved = "บันทึกแล้ว",
	deleted = "ลบ \"%s\" แล้ว",
	deleteConfirm = "แตะ × อีกครั้งเพื่อลบ",
	restored = "โหลดชุดที่บันทึกไว้ %d ชุด",
	noAnimate = "ไม่พบสคริปต์ Animate ในตัวละคร เปลี่ยน Animation ไม่ได้",

	errEmptyInput = "ยังไม่ได้วาง JSON วางข้อมูลลงในช่อง JSON แล้วลองใหม่",
	errJson = "อ่าน JSON ไม่ได้ ตรวจวงเล็บ { }, เครื่องหมาย , และ \" ให้ครบ ถ้าจะนำเข้าหลายชุดพร้อมกันให้ใส่เป็น [ {...}, {...} ]",
	errSmartQuotes = "พบเครื่องหมายคำพูดแบบโค้ง ให้เปลี่ยนเป็น \" ธรรมดา (แป้นพิมพ์มือถือมักแปลงให้เอง)",
	errNotObject = "ข้อมูลแต่ละชุดต้องเป็น object ที่ขึ้นต้นด้วย {",
	errType = "ฟิลด์ Type ต้องเป็น \"CustomAnimationSet\"",
	errName = "ต้องมีฟิลด์ Name ที่เป็นข้อความและไม่ว่าง",
	errData = "ต้องมีฟิลด์ Data ที่เป็น object",
	errCategory = "Data.%s ต้องเป็น object ที่ใช้ชื่อ Animation เป็น key เช่น { \"WalkAnim\": 123 }",
	errId = "Data.%s.%s ต้องเป็นตัวเลข Animation ID ที่มากกว่า 0",
	errEmpty = "ไม่พบ Animation ใน Data หมวดที่รองรับ: idle, walk, run, jump, fall, climb, swim, swimidle",
	errEditSingle = "โหมดแก้ไขรองรับ JSON ได้ครั้งละ 1 ชุด",
	setN = "ชุดที่ %d",
}

--====================================================================--
-- 2. UTILS
--====================================================================--

-- Signal แบบเบาๆ (ไม่ใช้ BindableEvent) handler แต่ละตัวรันใน thread ของตัวเอง
local Signal = {}
Signal.__index = Signal

function Signal.new()
	return setmetatable({ _fns = {} }, Signal)
end

function Signal:Connect(fn)
	table.insert(self._fns, fn)
	return {
		Disconnect = function()
			local i = table.find(self._fns, fn)
			if i then
				table.remove(self._fns, i)
			end
		end,
	}
end

function Signal:Fire(...)
	local args = table.pack(...)
	for _, fn in ipairs(table.clone(self._fns)) do
		task.spawn(function()
			local ok, err = pcall(fn, table.unpack(args, 1, args.n))
			if not ok then
				warn("[AnimationSwitcher] " .. tostring(err))
			end
		end)
	end
end

local TI_PRESS = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_FAST = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_MED = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TI_BACK = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local CIRCLE = UDim.new(1, 0)

local function R(px)
	return UDim.new(0, px)
end

local function tween(inst, info, props)
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end

local function slotColor(slot)
	if slot == 1 then
		return C.Slot1
	end
	return C.Slot2
end

-- สร้าง Instance พร้อมตั้งค่า property (ตั้ง Parent เป็นอย่างสุดท้ายเพื่อประสิทธิภาพ)
local function create(className, props)
	local inst = Instance.new(className)
	local parent = props.Parent
	props.Parent = nil
	for k, v in pairs(props) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(parent, radius)
	return create("UICorner", { CornerRadius = radius, Parent = parent })
end

local function stroke(parent, color, transparency, thickness)
	return create("UIStroke", {
		Color = color,
		Transparency = transparency,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

local function padding(parent, top, right, bottom, left)
	return create("UIPadding", {
		PaddingTop = UDim.new(0, top),
		PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom),
		PaddingLeft = UDim.new(0, left),
		Parent = parent,
	})
end

local function gradient(parent, c0, c1, rotation)
	return create("UIGradient", {
		Color = ColorSequence.new(c0, c1),
		Rotation = rotation or 0,
		Parent = parent,
	})
end

local function label(props)
	local p = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextColor3 = C.Text,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}
	for k, v in pairs(props) do
		p[k] = v
	end
	return create("TextLabel", p)
end

local function isPointer(input)
	local t = input.UserInputType
	return t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
end

-- เอฟเฟกต์กดปุ่ม: ย่อลงตอนกด เด้งกลับตอนปล่อย (ใช้ UIScale)
local function makePressable(button, scaleTarget, pressedScale)
	scaleTarget = scaleTarget or button
	pressedScale = pressedScale or 0.92
	local scale = scaleTarget:FindFirstChildOfClass("UIScale") or create("UIScale", { Parent = scaleTarget })
	local hovering = false
	if UserInputService.MouseEnabled then
		button.MouseEnter:Connect(function()
			hovering = true
			tween(scale, TI_FAST, { Scale = 1.05 })
		end)
		button.MouseLeave:Connect(function()
			hovering = false
			tween(scale, TI_FAST, { Scale = 1 })
		end)
	end
	button.InputBegan:Connect(function(input)
		if isPointer(input) then
			tween(scale, TI_PRESS, { Scale = pressedScale })
		end
	end)
	button.InputEnded:Connect(function(input)
		if isPointer(input) then
			local rest = 1
			if hovering and input.UserInputType ~= Enum.UserInputType.Touch then
				rest = 1.05
			end
			tween(scale, TI_BACK, { Scale = rest })
		end
	end)
	return scale
end

local function shake(inst)
	local base = inst.Position
	task.spawn(function()
		for _, dx in ipairs({ -5, 5, -3, 3, 0 }) do
			tween(inst, TweenInfo.new(0.04), {
				Position = UDim2.new(base.X.Scale, base.X.Offset + dx, base.Y.Scale, base.Y.Offset),
			})
			task.wait(0.045)
		end
		inst.Position = base
	end)
end

--====================================================================--
-- 3. STORE  (ข้อมูลล้วนๆ: ชุด Animation + Slot 1/2 + Slot ที่ใช้งานอยู่)
--====================================================================--
-- รูปแบบของแต่ละชุด: { Id, Name, Data = { idle = { Animation1 = 123, ... }, ... }, Rev }
-- Rev เพิ่มทุกครั้งที่แก้ไขข้อมูล เพื่อให้ระบบ Animation รู้ว่าต้องโหลดใหม่

local Store = {}

do
	local sets = {}
	local slots = {} -- slots[1], slots[2] = Id ของชุดที่ผูกไว้ (หรือ nil ถ้าว่าง)
	local activeSlot = 1
	local counter = 0

	Store.Changed = Signal.new()

	local function findIndex(id)
		for i, s in ipairs(sets) do
			if s.Id == id then
				return i
			end
		end
		return nil
	end

	-- ชื่อซ้ำจะต่อท้าย (2), (3) ให้เอง เพื่อไม่ให้สับสนบน UI
	local function uniqueName(name, ignoreId)
		local function taken(n)
			for _, s in ipairs(sets) do
				if s.Id ~= ignoreId and s.Name:lower() == n:lower() then
					return true
				end
			end
			return false
		end
		if not taken(name) then
			return name
		end
		local i = 2
		while taken(name .. " (" .. i .. ")") do
			i = i + 1
		end
		return name .. " (" .. i .. ")"
	end

	function Store.GetSets()
		return sets
	end

	function Store.GetSet(id)
		if not id then
			return nil
		end
		local i = findIndex(id)
		if i then
			return sets[i]
		end
		return nil
	end

	function Store.AddSet(name, data)
		counter = counter + 1
		local set = { Id = "set" .. counter, Name = uniqueName(name, nil), Data = data, Rev = 1 }
		table.insert(sets, set)
		Store.Changed:Fire("sets")
		return set
	end

	function Store.UpdateSet(id, name, data)
		local set = Store.GetSet(id)
		if not set then
			return nil
		end
		set.Name = uniqueName(name, id)
		set.Data = data
		set.Rev = set.Rev + 1
		Store.Changed:Fire("sets")
		return set
	end

	function Store.RemoveSet(id)
		local i = findIndex(id)
		if not i then
			return false
		end
		table.remove(sets, i)
		for slot = 1, 2 do
			if slots[slot] == id then
				slots[slot] = nil
			end
		end
		Store.Changed:Fire("sets")
		return true
	end

	function Store.GetSlotSetId(slot)
		return slots[slot]
	end

	function Store.GetSlotSet(slot)
		return Store.GetSet(slots[slot])
	end

	-- id = nil หมายถึงล้าง Slot
	function Store.AssignSlot(slot, id)
		slots[slot] = id
		Store.Changed:Fire("slots")
	end

	function Store.GetActiveSlot()
		return activeSlot
	end

	function Store.GetActiveSet()
		return Store.GetSlotSet(activeSlot)
	end

	function Store.SetActiveSlot(slot)
		if slot == activeSlot then
			return
		end
		activeSlot = slot
		Store.Changed:Fire("active")
	end

	-- Quick Switch: คืนค่า (สำเร็จไหม, Slot เป้าหมาย)
	function Store.ToggleSlot()
		local target = 3 - activeSlot
		if not Store.GetSlotSet(target) then
			return false, target
		end
		Store.SetActiveSlot(target)
		return true, target
	end

	-- ข้อมูลสำหรับบันทึกลงไฟล์ (เก็บ Animation ID เป็นข้อความ กันเลขยาวเพี้ยน)
	function Store.Export()
		local out = { Version = 1, Active = activeSlot, Slots = { 0, 0 }, Sets = {} }
		for i, s in ipairs(sets) do
			local data = {}
			for cat, entries in pairs(s.Data) do
				data[cat] = {}
				for name, id in pairs(entries) do
					data[cat][name] = string.format("%.0f", id)
				end
			end
			out.Sets[i] = { Type = "CustomAnimationSet", Name = s.Name, Data = data }
			for slot = 1, 2 do
				if slots[slot] == s.Id then
					out.Slots[slot] = i
				end
			end
		end
		return out
	end

	-- โหลดข้อมูลที่บันทึกไว้ (parsed = ชุดที่ผ่านการตรวจแล้ว, slotIndexes = ลำดับชุดของแต่ละ Slot)
	function Store.Restore(parsed, slotIndexes, active)
		sets = {}
		slots = {}
		for i, p in ipairs(parsed) do
			counter = counter + 1
			sets[i] = { Id = "set" .. counter, Name = uniqueName(p.Name, nil), Data = p.Data, Rev = 1 }
		end
		for slot = 1, 2 do
			local idx = slotIndexes and slotIndexes[slot]
			if type(idx) == "number" and sets[idx] then
				slots[slot] = sets[idx].Id
			end
		end
		if active == 1 or active == 2 then
			activeSlot = active
		end
		Store.Changed:Fire("restore")
	end
end

--====================================================================--
-- 4. IMPORTER  (ตรวจสอบ JSON ก่อนนำเข้า)
--====================================================================--

local Importer = {}

do
	local CATEGORY_LOOKUP = {}
	for _, c in ipairs(CONFIG.Categories) do
		CATEGORY_LOOKUP[c] = true
	end

	local function trim(s)
		return (s:gsub("^%s+", ""):gsub("%s+$", ""))
	end

	function Importer.SanitizeName(raw)
		local n = trim((tostring(raw):gsub("%c", " ")))
		local len = utf8.len(n)
		if len and len > CONFIG.MaxSetNameLength then
			n = n:sub(1, utf8.offset(n, CONFIG.MaxSetNameLength + 1) - 1)
		end
		return n
	end

	-- รับเลขล้วน หรือข้อความ "rbxassetid://123" / "123"
	local function parseAssetId(v)
		if type(v) == "number" then
			if v > 0 and v == math.floor(v) then
				return v
			end
			return nil
		end
		if type(v) == "string" then
			local digits = v:match("^%s*rbxassetid://(%d+)%s*$") or v:match("^%s*(%d+)%s*$")
			local n = digits and tonumber(digits)
			if n and n > 0 then
				return n
			end
		end
		return nil
	end

	local function sortedKeys(t)
		local keys = {}
		for k in pairs(t) do
			table.insert(keys, k)
		end
		table.sort(keys)
		return keys
	end

	-- ตรวจ 1 ชุด คืนค่า (set, nil) หรือ (nil, ข้อความ error)
	local function validateOne(obj, tag)
		local prefix = ""
		if tag then
			prefix = tag .. ": "
		end
		if type(obj) ~= "table" then
			return nil, prefix .. STR.errNotObject
		end
		if obj.Type ~= "CustomAnimationSet" then
			return nil, prefix .. STR.errType
		end
		if type(obj.Name) ~= "string" or Importer.SanitizeName(obj.Name) == "" then
			return nil, prefix .. STR.errName
		end
		if type(obj.Data) ~= "table" then
			return nil, prefix .. STR.errData
		end

		local data, warnings, total = {}, {}, 0
		for rawCat, entries in pairs(obj.Data) do
			local cat = nil
			if type(rawCat) == "string" then
				cat = rawCat:lower()
			end
			if not cat or not CATEGORY_LOOKUP[cat] then
				table.insert(warnings, tostring(rawCat))
			else
				if type(entries) ~= "table" then
					return nil, prefix .. string.format(STR.errCategory, cat)
				end
				local clean, count = {}, 0
				for animName, rawId in pairs(entries) do
					if type(animName) ~= "string" or animName == "" then
						return nil, prefix .. string.format(STR.errCategory, cat)
					end
					local id = parseAssetId(rawId)
					if not id then
						return nil, prefix .. string.format(STR.errId, cat, animName)
					end
					clean[animName] = id
					count = count + 1
				end
				if count > 0 then
					data[cat] = clean
					total = total + count
				end
			end
		end
		if total == 0 then
			return nil, prefix .. STR.errEmpty
		end
		return { Name = Importer.SanitizeName(obj.Name), Data = data, Warnings = warnings }, nil
	end

	-- รับข้อความ JSON (1 ชุด หรือ array ของหลายชุด)
	-- คืนค่า (รายการชุด, nil, รายการหมวดที่ข้าม) หรือ (nil, ข้อความ error)
	function Importer.Parse(text)
		text = trim(text or "")
		if text == "" then
			return nil, STR.errEmptyInput
		end

		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(text)
		end)
		if not ok or type(decoded) ~= "table" then
			for _, cp in ipairs({ 0x201C, 0x201D }) do
				if text:find(utf8.char(cp), 1, true) then
					return nil, STR.errSmartQuotes
				end
			end
			return nil, STR.errJson
		end

		return Importer.ParseValue(decoded)
	end

	-- รับค่าที่ decode แล้ว (1 ชุด หรือ array ของหลายชุด)
	function Importer.ParseValue(decoded)
		local list = { decoded }
		if decoded[1] ~= nil then
			list = decoded
		end

		local results, skipped = {}, {}
		for i, obj in ipairs(list) do
			local tag = nil
			if #list > 1 then
				tag = string.format(STR.setN, i)
			end
			local set, err = validateOne(obj, tag)
			if not set then
				return nil, err
			end
			for _, w in ipairs(set.Warnings) do
				table.insert(skipped, w)
			end
			table.insert(results, set)
		end
		return results, nil, skipped
	end

	local function jsonString(s)
		s = s:gsub("%c", " "):gsub("\\", "\\\\"):gsub("\"", "\\\"")
		return "\"" .. s .. "\""
	end

	-- แปลงชุดกลับเป็น JSON อ่านง่าย (ใช้ตอนกดแก้ไข) เขียนเองเพื่อให้ Animation ID ยาวๆ ไม่ถูกแปลงเป็นรูป 1e+14
	function Importer.Serialize(set)
		local lines = {
			"{",
			"  \"Type\": \"CustomAnimationSet\",",
			"  \"Name\": " .. jsonString(set.Name) .. ",",
			"  \"Data\": {",
		}
		local cats = {}
		for _, cat in ipairs(CONFIG.Categories) do
			if set.Data[cat] then
				table.insert(cats, cat)
			end
		end
		for ci, cat in ipairs(cats) do
			table.insert(lines, "    \"" .. cat .. "\": {")
			local names = sortedKeys(set.Data[cat])
			for ni, name in ipairs(names) do
				local comma = ""
				if ni < #names then
					comma = ","
				end
				table.insert(lines, string.format("      %s: %.0f%s", jsonString(name), set.Data[cat][name], comma))
			end
			local catComma = ""
			if ci < #cats then
				catComma = ","
			end
			table.insert(lines, "    }" .. catComma)
		end
		table.insert(lines, "  }")
		table.insert(lines, "}")
		return table.concat(lines, "\n")
	end

	function Importer.Summary(set)
		local cats, anims = 0, 0
		for _, entries in pairs(set.Data) do
			cats = cats + 1
			for _ in pairs(entries) do
				anims = anims + 1
			end
		end
		return string.format(STR.summary, cats, anims)
	end
end

--====================================================================--
-- 5. ANIMATION SYSTEM  (ไม่รู้จัก UI / Store)
--====================================================================--
-- วิธีทำงาน: แก้ AnimationId ในสคริปต์ Animate มาตรฐานของตัวละคร
-- (Animate.idle / walk / run / jump / fall / climb / swim / swimidle)
-- โครงสร้าง JSON ของ Animation Set จึงตรงกับ Animate โดยตรง ไม่ต้อง Respawn
--   * จำค่า Animation เดิมของตัวละครไว้ก่อน เพื่อคืนค่าเมื่อเปลี่ยนชุดหรือหมวดที่ชุดไม่มี
--   * หยุด AnimationTrack เก่าของ Animate แล้วรีสตาร์ท Animate เพื่อให้ท่าใหม่เล่นทันที
--   * เมื่อ Respawn จะนำชุดที่เลือกไว้กลับมาใช้อัตโนมัติ

local AnimationSystem = {}

do
	local CREATED_ATTR = "ASU_Created"
	local ORIGINAL_ATTR = "ASU_Original"

	local state = {
		character = nil,
		humanoid = nil,
		animate = nil,
		modified = false, -- ตัวละครนี้ถูกเปลี่ยน Animation ไปแล้วหรือยัง
		ready = false,
	}

	local desired = nil -- ชุดที่ควรใช้งาน (nil = ใช้ค่าเริ่มต้นของ Roblox)
	local desiredKey = "default"
	local busy = false
	local dirty = false

	AnimationSystem.Status = Signal.new() -- Fire("warn", ข้อความ)

	local function toUri(id)
		return "rbxassetid://" .. string.format("%.0f", id)
	end

	local function setScriptRunning(scriptObj, running)
		local ok = pcall(function()
			scriptObj.Enabled = running
		end)
		if not ok then
			pcall(function()
				scriptObj.Disabled = not running
			end)
		end
	end

	local function forEachAnimation(animate, fn)
		for _, cat in ipairs(CONFIG.Categories) do
			local folder = animate:FindFirstChild(cat)
			if folder then
				for _, child in ipairs(folder:GetChildren()) do
					if child:IsA("Animation") then
						fn(cat, folder, child)
					end
				end
			end
		end
	end

	-- จำ AnimationId เดิมไว้ที่ตัว Animation เอง ถ้ารันสคริปต์ซ้ำ ค่าเดิมยังอยู่ ไม่ปนกับค่าที่เราแก้
	local function snapshotDefaults(animate)
		forEachAnimation(animate, function(_, _, anim)
			if anim:GetAttribute(CREATED_ATTR) == nil and anim:GetAttribute(ORIGINAL_ATTR) == nil then
				anim:SetAttribute(ORIGINAL_ATTR, anim.AnimationId)
			end
		end)
	end

	-- คืนค่า Animation เดิม และลบอันที่ระบบนี้สร้างเพิ่ม
	local function restoreDefaults(animate)
		forEachAnimation(animate, function(_, _, anim)
			if anim:GetAttribute(CREATED_ATTR) then
				anim:Destroy()
			else
				local original = anim:GetAttribute(ORIGINAL_ATTR)
				if original and anim.AnimationId ~= original then
					anim.AnimationId = original
				end
			end
		end)
	end

	local function applySetData(animate, set)
		for _, cat in ipairs(CONFIG.Categories) do
			local entries = set.Data[cat]
			local folder = animate:FindFirstChild(cat)
			if entries and folder then
				local names = {}
				for name in pairs(entries) do
					table.insert(names, name)
				end
				table.sort(names)
				local fallbackUri = toUri(entries[names[1]])

				-- Animation ที่มีอยู่แล้ว: ใช้ ID ตามชื่อ ถ้าชุดไม่มีชื่อนี้ให้ใช้ ID แรกของชุด
				-- เพื่อไม่ให้ท่าเดิมของ Roblox ถูกสุ่มเล่นปนกับท่าใหม่
				for _, child in ipairs(folder:GetChildren()) do
					if child:IsA("Animation") then
						local id = entries[child.Name]
						if id then
							child.AnimationId = toUri(id)
						else
							child.AnimationId = fallbackUri
						end
					end
				end

				-- ชื่อที่ยังไม่มีในโฟลเดอร์: สร้างเพิ่ม
				for _, name in ipairs(names) do
					if not folder:FindFirstChild(name) then
						local anim = Instance.new("Animation")
						anim.Name = name
						anim.AnimationId = toUri(entries[name])
						anim:SetAttribute(CREATED_ATTR, true)
						anim.Parent = folder
					end
				end
			end
		end
	end

	-- หยุด Track เก่าที่มาจาก Animate เท่านั้น (ไม่แตะ Track ของเครื่องมือ/เกมอื่น) แล้วรีสตาร์ท Animate
	local function refreshAnimate(animate, humanoid)
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				local anim = track.Animation
				if anim and anim:IsDescendantOf(animate) then
					track:Stop(0.1)
					task.delay(0.2, function()
						pcall(function()
							track:Destroy()
						end)
					end)
				end
			end
		end
		setScriptRunning(animate, false)
		task.wait()
		if animate.Parent then
			setScriptRunning(animate, true)
		end
	end

	local function applyNow(set)
		local animate = state.animate
		local humanoid = state.humanoid
		if not (state.ready and animate and animate.Parent and humanoid and humanoid.Parent) then
			return
		end
		if not set and not state.modified then
			return -- ไม่มีอะไรต้องเปลี่ยน
		end
		restoreDefaults(animate)
		if set then
			applySetData(animate, set)
			state.modified = true
		else
			state.modified = false
		end
		refreshAnimate(animate, humanoid)
	end

	-- คิวงาน: ถ้ามีคำสั่งเข้ามาระหว่างกำลังทำงาน จะวนทำซ้ำด้วยชุดล่าสุดอีกรอบ
	local function pump()
		if busy then
			dirty = true
			return
		end
		busy = true
		repeat
			dirty = false
			local ok, err = pcall(applyNow, desired)
			if not ok then
				warn("[AnimationSwitcher] " .. tostring(err))
			end
		until not dirty
		busy = false
	end

	-- กำหนดชุดที่ต้องการใช้ (nil = กลับไปใช้ค่าเริ่มต้น)
	function AnimationSystem.SetActiveSet(set)
		local key = "default"
		if set then
			key = set.Id .. ":" .. set.Rev
		end
		if key == desiredKey then
			return
		end
		desiredKey = key
		desired = set
		pump()
	end

	local function onCharacterAdded(character)
		state.ready = false
		state.character = character
		state.animate = nil
		state.humanoid = nil
		state.modified = false

		local humanoid = character:WaitForChild("Humanoid", 15)
		local animate = character:WaitForChild("Animate", 15)
		if state.character ~= character then
			return -- มีตัวละครใหม่มาแทนแล้ว
		end
		if not humanoid or not animate then
			AnimationSystem.Status:Fire("warn", STR.noAnimate)
			return
		end

		task.wait(0.2) -- ให้ Animate เริ่มทำงานก่อน
		if state.character ~= character or not animate.Parent then
			return
		end

		state.humanoid = humanoid
		state.animate = animate
		snapshotDefaults(animate)
		state.ready = true
		pump() -- นำชุดที่เลือกไว้กลับมาใช้หลัง Respawn
	end

	-- ใช้ตอนรันสคริปต์ซ้ำ/ปิดระบบ: คืนท่าเดิมของตัวละคร
	function AnimationSystem.Shutdown()
		AnimationSystem.SetActiveSet(nil)
	end

	function AnimationSystem.Init()
		Janitor.Add(LocalPlayer.CharacterAdded:Connect(onCharacterAdded))
		if LocalPlayer.Character then
			task.spawn(onCharacterAdded, LocalPlayer.Character)
		end
	end
end

--====================================================================--
-- 6. UI  (อ่าน/เขียนข้อมูลผ่าน Store เท่านั้น ไม่แตะ Animation โดยตรง)
--====================================================================--

local UI = {}

function UI.Build()
	-- กันสร้าง UI ซ้ำ: ถ้ามีของเก่าค้างอยู่ให้ลบก่อน
	local uiParent = getUiParent()
	for _, container in ipairs({ uiParent, PlayerGui }) do
		local old = container:FindFirstChild(CONFIG.GuiName)
		if old then
			old:Destroy()
		end
	end

	local S = CONFIG.ButtonSize

	local gui = create("ScreenGui", {
		Name = CONFIG.GuiName,
		ResetOnSpawn = false, -- UI ไม่หายตอน Respawn
		DisplayOrder = CONFIG.DisplayOrder,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = uiParent,
	})
	Janitor.Add(gui)

	------------------------------------------------------------------
	-- Toast (ข้อความแจ้งสั้นๆ กลางจอด้านบน)
	------------------------------------------------------------------
	local toast = create("Frame", {
		Name = "Toast",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(0, 38),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = C.Window,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 50,
		Parent = gui,
	})
	corner(toast, CIRCLE)
	local toastStroke = stroke(toast, C.White, 1, 1.2)
	padding(toast, 0, 16, 0, 16)
	local toastText = label({
		Size = UDim2.fromOffset(0, 38),
		AutomaticSize = Enum.AutomaticSize.X,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 51,
		Parent = toast,
	})

	local toastToken = 0
	local function showToast(text, accent)
		accent = accent or C.White
		toastToken = toastToken + 1
		local token = toastToken
		toastText.Text = text
		toastStroke.Color = accent
		toast.Visible = true
		toast.Position = UDim2.new(0.5, 0, 0, 2)
		local strokeAlpha = 0.3
		if accent == C.White then
			strokeAlpha = 0.75
		end
		tween(toast, TI_MED, { BackgroundTransparency = 0.06, Position = UDim2.new(0.5, 0, 0, 12) })
		tween(toastStroke, TI_MED, { Transparency = strokeAlpha })
		tween(toastText, TI_MED, { TextTransparency = 0 })
		task.delay(2.6, function()
			if token ~= toastToken then
				return
			end
			tween(toast, TI_MED, { BackgroundTransparency = 1 })
			tween(toastStroke, TI_MED, { Transparency = 1 })
			tween(toastText, TI_MED, { TextTransparency = 1 })
			task.delay(0.3, function()
				if token == toastToken then
					toast.Visible = false
				end
			end)
		end)
	end

	------------------------------------------------------------------
	-- ปุ่มลอย 2 ปุ่ม (มุมซ้ายบน ใต้โลโก้ Roblox)
	------------------------------------------------------------------
	local buttonRow = create("Frame", {
		Name = "FloatingButtons",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(CONFIG.ButtonOffset.X, CONFIG.ButtonOffset.Y),
		Size = UDim2.fromOffset(S * 2 + CONFIG.ButtonGap, S),
		Parent = gui,
	})

	local function roundButton(name, x)
		local btn = create("TextButton", {
			Name = name,
			Text = "",
			AutoButtonColor = false,
			Position = UDim2.fromOffset(x, 0),
			Size = UDim2.fromOffset(S, S),
			BackgroundColor3 = Color3.fromRGB(22, 24, 30),
			BackgroundTransparency = 0.2,
			Parent = buttonRow,
		})
		corner(btn, CIRCLE)
		local st = stroke(btn, C.White, 0.82, 1.2)
		makePressable(btn, btn, 0.88)
		return btn, st
	end

	-- ปุ่ม 1: Animation Menu (ไอคอนแท่งสามแท่งแบบ equalizer วาดด้วย Frame)
	local menuBtn, menuStroke = roundButton("AnimationMenu", 0)
	local bars = create("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(20, 20),
		Parent = menuBtn,
	})
	for i, h in ipairs({ 10, 20, 14 }) do
		local bar = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, 3 + (i - 1) * 7, 0.5, 0),
			Size = UDim2.fromOffset(4, h),
			BackgroundColor3 = C.White,
			Parent = bars,
		})
		corner(bar, CIRCLE)
	end

	-- ปุ่ม 2: Quick Switch (สีตาม Slot ที่ใช้งาน: แดง = 1, ฟ้า = 2)
	local quickBtn, quickStroke = roundButton("QuickSwitch", S + CONFIG.ButtonGap)
	quickBtn.BackgroundColor3 = C.Slot1
	quickBtn.BackgroundTransparency = 0.05
	gradient(quickBtn, C.White, Color3.fromRGB(196, 196, 196), 90)
	local quickLabel = label({
		Text = "1",
		Font = Enum.Font.GothamBold,
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		Parent = quickBtn,
	})

	local function pulse(color)
		local ring = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Parent = quickBtn,
		})
		corner(ring, CIRCLE)
		local ringStroke = stroke(ring, color, 0.1, 2.5)
		tween(ring, TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(1.9, 1.9),
		})
		local fade = tween(ringStroke, TweenInfo.new(0.45), { Transparency = 1 })
		fade.Completed:Connect(function()
			ring:Destroy()
		end)
	end

	local function refreshQuick()
		local slot = Store.GetActiveSlot()
		local col = slotColor(slot)
		tween(quickBtn, TI_MED, { BackgroundColor3 = col })
		tween(quickStroke, TI_MED, { Color = col, Transparency = 0.35 })
		if quickLabel.Text ~= tostring(slot) then
			quickLabel.Text = tostring(slot)
			quickLabel.TextSize = 11
			tween(quickLabel, TI_BACK, { TextSize = 20 })
		end
	end

	quickBtn.Activated:Connect(function()
		local ok, target = Store.ToggleSlot()
		if ok then
			pulse(slotColor(target))
			showToast(string.format(STR.toastSwitched, target, Store.GetSlotSet(target).Name), slotColor(target))
		else
			shake(quickBtn)
			showToast(string.format(STR.toastSlotEmpty, target), C.Danger)
		end
	end)

	------------------------------------------------------------------
	-- Animation Manager (หน้าต่างหลัก)  Root > Shadow + Window(CanvasGroup)
	------------------------------------------------------------------
	local root = create("Frame", {
		Name = "ManagerRoot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(360, 440),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	local rootScale = create("UIScale", { Scale = 0.9, Parent = root })

	-- เงาบางๆ: ซ้อนกรอบโปร่งแสง 3 ชั้น ให้ขอบเงานุ่ม
	local shadows = {}
	local shadowAlpha = { 0.84, 0.9, 0.95 }
	for i = 1, 3 do
		local s = create("Frame", {
			Name = "Shadow" .. i,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 6),
			Size = UDim2.new(1, i * 8, 1, i * 8),
			BackgroundColor3 = C.Black,
			BackgroundTransparency = 1,
			Parent = root,
		})
		corner(s, R(20 + i * 4))
		shadows[i] = s
	end

	-- Dark glass: พื้นไล่เฉดเข้ม + โปร่งแสงเล็กน้อย + ขอบ UIStroke ไล่ความจาง
	-- หมายเหตุ: ห้ามใส่ UIGradient ที่ CanvasGroup โดยตรง เพราะจะคูณสีทุกอย่างข้างใน (ตัวอักษรจะมืด)
	-- จึงแยกพื้นหลังไล่เฉดไว้ใน Frame "Bg" ต่างหาก
	local window = create("CanvasGroup", {
		Name = "Window",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Active = true,
		Parent = root,
	})
	corner(window, R(20))
	local windowBg = create("Frame", {
		Name = "Bg",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Parent = window,
	})
	corner(windowBg, R(20))
	gradient(windowBg, C.WindowTop, C.Window, 90)
	local winStroke = stroke(window, C.White, 0.65, 1.2)
	create("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0.7) }),
		Parent = winStroke,
	})

	-- แถบหัวข้อ (ลากหน้าต่างได้จากตรงนี้)
	local titleBar = create("Frame", {
		Name = "TitleBar",
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundTransparency = 1,
		Active = true,
		Parent = window,
	})
	local badge = create("Frame", {
		Position = UDim2.fromOffset(16, 16),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = C.White,
		Parent = titleBar,
	})
	corner(badge, R(8))
	gradient(badge, C.Slot1, C.Slot2, 45)
	label({
		Text = "Animation Manager",
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		Position = UDim2.fromOffset(52, 9),
		Size = UDim2.new(1, -110, 0, 20),
		Parent = titleBar,
	})
	local statusLabel = label({
		Text = "",
		TextSize = 12,
		TextColor3 = C.SubText,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(52, 30),
		Size = UDim2.new(1, -110, 0, 18),
		Parent = titleBar,
	})
	local closeBtn = create("TextButton", {
		Name = "Close",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(32, 32),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.92,
		Parent = titleBar,
	})
	corner(closeBtn, CIRCLE)
	for _, rot in ipairs({ 45, -45 }) do
		local bar = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(14, 2),
			Rotation = rot,
			BackgroundColor3 = C.Text,
			BorderSizePixel = 0,
			Parent = closeBtn,
		})
		corner(bar, CIRCLE)
	end
	makePressable(closeBtn, closeBtn, 0.88)

	create("Frame", {
		Position = UDim2.fromOffset(0, 56),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
		Parent = window,
	})

	-- ขนาดหน้าต่างปรับตามหน้าจอ (มือถือแนวตั้ง/แนวนอน และ PC)
	local function layoutWindow()
		local vp = gui.AbsoluteSize
		root.Size = UDim2.fromOffset(math.clamp(vp.X - 24, 280, 380), math.clamp(vp.Y - 36, 260, 480))
	end

	local function currentCenter()
		local vp = gui.AbsoluteSize
		local p = root.Position
		return Vector2.new(p.X.Scale * vp.X + p.X.Offset, p.Y.Scale * vp.Y + p.Y.Offset)
	end

	-- กำหนดจุดกึ่งกลางหน้าต่าง โดยไม่ให้หลุดขอบจอ
	local function setCenter(c)
		local vp = gui.AbsoluteSize
		local half = Vector2.new(root.Size.X.Offset, root.Size.Y.Offset) / 2
		local x = math.clamp(c.X, half.X, math.max(half.X, vp.X - half.X))
		local y = math.clamp(c.Y, half.Y, math.max(half.Y, vp.Y - half.Y))
		root.Position = UDim2.fromOffset(x, y)
	end

	layoutWindow()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		layoutWindow()
		setCenter(currentCenter())
	end)

	-- ลากหน้าต่าง รองรับทั้งเมาส์และสัมผัส
	do
		local dragging = false
		local dragInput = nil
		local dragStart = nil
		local startCenter = nil
		titleBar.InputBegan:Connect(function(input)
			if isPointer(input) then
				dragging = true
				dragStart = input.Position
				startCenter = currentCenter()
				input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End then
						dragging = false
					end
				end)
			end
		end)
		titleBar.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
				dragInput = input
			end
		end)
		Janitor.Add(UserInputService.InputChanged:Connect(function(input)
			if dragging and input == dragInput then
				local d = input.Position - dragStart
				setCenter(startCenter + Vector2.new(d.X, d.Y))
			end
		end))
	end

	-- พื้นที่เนื้อหา: มี 2 มุมมอง (main = รายการ, editor = Import/Edit) สไลด์สลับกัน
	local body = create("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(0, 57),
		Size = UDim2.new(1, 0, 1, -57),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Parent = window,
	})

	local function scroller(name, parent)
		return create("ScrollingFrame", {
			Name = name,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = C.White,
			ScrollBarImageTransparency = 0.7,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			Parent = parent,
		})
	end

	local mainView = scroller("Main", body)
	padding(mainView, 14, 14, 16, 14)
	create("UIListLayout", { Padding = R(10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = mainView })

	local editorView = scroller("Editor", body)
	editorView.Position = UDim2.fromScale(1, 0)
	editorView.Visible = false
	padding(editorView, 14, 14, 16, 14)
	create("UIListLayout", { Padding = R(10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = editorView })

	local function primaryButton(parent, text, props)
		local p = {
			Text = "",
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 0, 46),
			BackgroundColor3 = C.White,
			Parent = parent,
		}
		for k, v in pairs(props or {}) do
			p[k] = v
		end
		local btn = create("TextButton", p)
		corner(btn, R(14))
		gradient(btn, C.Slot1, C.Slot2, 20)
		local txt = label({
			Text = text,
			Font = Enum.Font.GothamBold,
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Parent = btn,
		})
		makePressable(btn, btn, 0.96)
		return btn, txt
	end

	local function chip(parent, text, order, width)
		local b = create("TextButton", {
			Text = text,
			AutoButtonColor = false,
			Font = Enum.Font.GothamBold,
			TextSize = 13,
			TextColor3 = C.Text,
			Size = UDim2.fromOffset(width, 30),
			BackgroundColor3 = C.White,
			BackgroundTransparency = 0.92,
			LayoutOrder = order,
			Parent = parent,
		})
		corner(b, R(15))
		makePressable(b, b, 0.86)
		return b
	end

	------------------------------------------------------------------
	-- Editor view: ใช้ร่วมกันทั้ง Import (วาง JSON) และ Edit (แก้ชุดเดิม)
	------------------------------------------------------------------
	local editor = { mode = "import", setId = nil, assign = { false, false } }
	local currentView = "main"

	local function textBox(props)
		local p = {
			Text = "",
			Font = Enum.Font.GothamMedium,
			TextSize = 14,
			TextColor3 = C.Text,
			PlaceholderColor3 = C.SubText,
			ClearTextOnFocus = false,
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundColor3 = Color3.fromRGB(8, 10, 16),
			BackgroundTransparency = 0.3,
		}
		for k, v in pairs(props) do
			p[k] = v
		end
		local box = create("TextBox", p)
		corner(box, R(12))
		local st = stroke(box, C.White, 0.9, 1)
		padding(box, 10, 12, 10, 12)
		box.Focused:Connect(function()
			tween(st, TI_FAST, { Transparency = 0.5 })
		end)
		box.FocusLost:Connect(function()
			tween(st, TI_FAST, { Transparency = 0.9 })
		end)
		return box
	end

	local edHeader = create("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Parent = editorView,
	})
	local backBtn = create("TextButton", {
		Text = "Back",
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = C.Text,
		Position = UDim2.fromOffset(0, 2),
		Size = UDim2.fromOffset(58, 30),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.92,
		Parent = edHeader,
	})
	corner(backBtn, CIRCLE)
	makePressable(backBtn, backBtn, 0.92)
	local edTitle = label({
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		Position = UDim2.fromOffset(70, 0),
		Size = UDim2.new(1, -70, 1, 0),
		Parent = edHeader,
	})

	label({
		Text = "Name",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.SubText,
		Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = 2,
		Parent = editorView,
	})
	local nameBox = textBox({
		Size = UDim2.new(1, 0, 0, 42),
		PlaceholderText = STR.namePlaceholderImport,
		LayoutOrder = 3,
		Parent = editorView,
	})

	label({
		Text = "JSON",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.SubText,
		Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = 4,
		Parent = editorView,
	})
	local jsonBox = textBox({
		Size = UDim2.new(1, 0, 0, 170),
		AutomaticSize = Enum.AutomaticSize.Y,
		Font = Enum.Font.Code,
		TextSize = 13,
		MultiLine = true,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		PlaceholderText = STR.jsonPlaceholder,
		LayoutOrder = 5,
		Parent = editorView,
	})

	local errorLabel = label({
		TextSize = 13,
		TextColor3 = C.Danger,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
		LayoutOrder = 6,
		Parent = editorView,
	})

	-- เลือก Slot ที่จะใส่ชุดที่นำเข้า (เฉพาะโหมด Import)
	local assignRow = create("Frame", {
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundTransparency = 1,
		LayoutOrder = 7,
		Parent = editorView,
	})
	label({
		Text = STR.assignLabel,
		TextSize = 13,
		TextColor3 = C.SubText,
		Size = UDim2.new(1, -140, 1, 0),
		Parent = assignRow,
	})
	local assignHolder = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(134, 32),
		BackgroundTransparency = 1,
		Parent = assignRow,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = R(6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = assignHolder,
	})
	local assignChips = {}
	local function styleAssign(slot)
		local on = editor.assign[slot]
		local col = slotColor(slot)
		local bg = C.White
		local bgAlpha = 0.92
		local fg = col
		if on then
			bg = col
			bgAlpha = 0
			fg = C.White
		end
		tween(assignChips[slot], TI_FAST, { BackgroundColor3 = bg, BackgroundTransparency = bgAlpha, TextColor3 = fg })
	end
	for slot = 1, 2 do
		local b = chip(assignHolder, "Slot " .. slot, slot, 64)
		b.Size = UDim2.fromOffset(64, 32)
		b.TextColor3 = slotColor(slot)
		b.Activated:Connect(function()
			editor.assign[slot] = not editor.assign[slot]
			styleAssign(slot)
		end)
		assignChips[slot] = b
	end

	local btnRow = create("Frame", {
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundTransparency = 1,
		LayoutOrder = 8,
		Parent = editorView,
	})
	local cancelBtn = create("TextButton", {
		Text = "Cancel",
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = C.SubText,
		Size = UDim2.new(0.36, -5, 1, 0),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.92,
		Parent = btnRow,
	})
	corner(cancelBtn, R(14))
	makePressable(cancelBtn, cancelBtn, 0.96)
	local submitBtn, submitText = primaryButton(btnRow, "Import", {
		Position = UDim2.new(0.36, 5, 0, 0),
		Size = UDim2.new(0.64, -5, 1, 0),
	})

	local function showView(name)
		if name == currentView then
			return
		end
		currentView = name
		if name == "editor" then
			editorView.Visible = true
			editorView.Position = UDim2.fromScale(1, 0)
			tween(editorView, TI_MED, { Position = UDim2.fromScale(0, 0) })
			tween(mainView, TI_MED, { Position = UDim2.fromScale(-0.3, 0) })
			task.delay(0.3, function()
				if currentView == "editor" then
					mainView.Visible = false
				end
			end)
		else
			nameBox:ReleaseFocus()
			jsonBox:ReleaseFocus()
			mainView.Visible = true
			tween(mainView, TI_MED, { Position = UDim2.fromScale(0, 0) })
			tween(editorView, TI_MED, { Position = UDim2.fromScale(1, 0) })
			task.delay(0.3, function()
				if currentView == "main" then
					editorView.Visible = false
				end
			end)
		end
	end

	local function setEditorError(msg)
		if msg then
			errorLabel.Text = msg
			errorLabel.Visible = true
			shake(submitBtn)
		else
			errorLabel.Visible = false
		end
	end

	local function openEditor(mode, setId)
		editor.mode = mode
		editor.setId = setId
		editor.assign = { false, false }
		errorLabel.Visible = false
		if mode == "edit" then
			local set = Store.GetSet(setId)
			if not set then
				return
			end
			edTitle.Text = "Edit animation set"
			nameBox.PlaceholderText = STR.namePlaceholderEdit
			nameBox.Text = set.Name
			jsonBox.Text = Importer.Serialize(set)
			submitText.Text = "Save changes"
			assignRow.Visible = false
		else
			edTitle.Text = "Import animation set"
			nameBox.PlaceholderText = STR.namePlaceholderImport
			nameBox.Text = ""
			jsonBox.Text = ""
			submitText.Text = "Import"
			assignRow.Visible = true
			styleAssign(1)
			styleAssign(2)
		end
		editorView.CanvasPosition = Vector2.new(0, 0)
		showView("editor")
	end

	local function submitEditor()
		local parsed, err, skipped = Importer.Parse(jsonBox.Text)
		if not parsed then
			setEditorError(err)
			return
		end
		local nameOverride = ""
		if Importer.SanitizeName(nameBox.Text) ~= "" then
			nameOverride = Importer.SanitizeName(nameBox.Text)
		end

		if editor.mode == "edit" then
			if #parsed ~= 1 then
				setEditorError(STR.errEditSingle)
				return
			end
			local set = Store.GetSet(editor.setId)
			if not set then
				showView("main")
				return
			end
			-- ถ้าแก้ช่อง Name ใช้ชื่อจากช่อง ถ้าไม่แก้ใช้ Name ใน JSON
			local finalName = parsed[1].Name
			if nameOverride ~= "" and nameOverride ~= set.Name then
				finalName = nameOverride
			end
			Store.UpdateSet(set.Id, finalName, parsed[1].Data)
			showToast(STR.saved, C.Success)
			showView("main")
			return
		end

		local firstId = nil
		for i, p in ipairs(parsed) do
			local name = p.Name
			if i == 1 and #parsed == 1 and nameOverride ~= "" then
				name = nameOverride
			end
			local added = Store.AddSet(name, p.Data)
			if not firstId then
				firstId = added.Id
			end
		end
		for slot = 1, 2 do
			if editor.assign[slot] and firstId then
				Store.AssignSlot(slot, firstId)
			end
		end
		if skipped and #skipped > 0 then
			showToast(string.format(STR.importedSkipped, #parsed, table.concat(skipped, ", ")), C.Success)
		else
			showToast(string.format(STR.imported, #parsed), C.Success)
		end
		showView("main")
	end

	backBtn.Activated:Connect(function()
		showView("main")
	end)
	cancelBtn.Activated:Connect(function()
		showView("main")
	end)
	submitBtn.Activated:Connect(submitEditor)
	jsonBox:GetPropertyChangedSignal("Text"):Connect(function()
		if errorLabel.Visible then
			errorLabel.Visible = false
		end
	end)

	------------------------------------------------------------------
	-- Main view: Slots + Library
	------------------------------------------------------------------
	local function sectionLabel(text, order)
		return label({
			Text = text,
			Font = Enum.Font.GothamBold,
			TextSize = 13,
			TextColor3 = C.SubText,
			Size = UDim2.new(1, 0, 0, 16),
			LayoutOrder = order,
			Parent = mainView,
		})
	end

	sectionLabel("Slots", 1)
	local slotsRow = create("Frame", {
		Name = "SlotsRow",
		Size = UDim2.new(1, 0, 0, 94),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
		Parent = mainView,
	})

	local slotCards = {}
	for i = 1, 2 do
		local col = slotColor(i)
		local xScale = 0
		local xOffset = 0
		if i == 2 then
			xScale = 0.5
			xOffset = 5
		end
		local card = create("TextButton", {
			Name = "Slot" .. i,
			Text = "",
			AutoButtonColor = false,
			Position = UDim2.new(xScale, xOffset, 0, 0),
			Size = UDim2.new(0.5, -5, 1, 0),
			BackgroundColor3 = C.Panel,
			BackgroundTransparency = 0.2,
			Parent = slotsRow,
		})
		corner(card, R(14))
		local st = stroke(card, col, 0.65, 1.5)
		local tint = create("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = col,
			BackgroundTransparency = 0.92,
			BorderSizePixel = 0,
			Parent = card,
		})
		corner(tint, R(14))
		create("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0, 1), Parent = tint })

		label({
			Text = "Slot " .. i,
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			TextColor3 = col,
			Position = UDim2.fromOffset(12, 10),
			Size = UDim2.new(0.5, 0, 0, 16),
			Parent = card,
		})
		local activeBadge = create("Frame", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 9),
			Size = UDim2.fromOffset(46, 18),
			BackgroundColor3 = col,
			Visible = false,
			Parent = card,
		})
		corner(activeBadge, CIRCLE)
		label({
			Text = "Active",
			Font = Enum.Font.GothamBold,
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Parent = activeBadge,
		})
		local nameLabel = label({
			Font = Enum.Font.GothamBold,
			TextSize = 15,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(12, 32),
			Size = UDim2.new(1, -24, 0, 22),
			Parent = card,
		})
		local hintLabel = label({
			TextSize = 11,
			TextColor3 = C.SubText,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.fromOffset(12, 57),
			Size = UDim2.new(1, -24, 0, 30),
			Parent = card,
		})
		makePressable(card, card, 0.96)
		card.Activated:Connect(function()
			if Store.GetSlotSet(i) then
				Store.SetActiveSlot(i)
			else
				showToast(string.format(STR.toastSlotEmpty, i), C.Danger)
			end
		end)
		slotCards[i] = { stroke = st, tint = tint, badge = activeBadge, name = nameLabel, hint = hintLabel }
	end

	local libHeader = create("Frame", {
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		LayoutOrder = 3,
		Parent = mainView,
	})
	label({
		Text = "Library",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.SubText,
		Size = UDim2.new(0.5, 0, 1, 0),
		Parent = libHeader,
	})
	local countLabel = label({
		Text = "0",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.SubText,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		Parent = libHeader,
	})

	local listFrame = create("Frame", {
		Name = "List",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 4,
		Parent = mainView,
	})
	create("UIListLayout", { Padding = R(8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = listFrame })
	local emptyLabel = label({
		Text = STR.emptyLibrary,
		TextSize = 13,
		TextColor3 = C.SubText,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 64),
		LayoutOrder = 0,
		Parent = listFrame,
	})

	local importBtn = primaryButton(mainView, "+  Import animation set", { LayoutOrder = 5 })
	importBtn.Activated:Connect(function()
		openEditor("import", nil)
	end)

	-- แถวของแต่ละชุดในคลัง: ชื่อ + จำนวน + ปุ่มผูก Slot 1 / Slot 2 / แก้ไข / ลบ
	local rows = {}

	local function buildRow(set)
		local latest = set
		local armed = false

		local row = create("Frame", {
			Name = set.Id,
			Size = UDim2.new(1, 0, 0, 62),
			BackgroundColor3 = C.Panel,
			BackgroundTransparency = 0.3,
			Parent = listFrame,
		})
		corner(row, R(14))
		local rowStroke = stroke(row, C.White, 0.92, 1.2)
		local rowScale = create("UIScale", { Scale = 0.92, Parent = row })
		tween(rowScale, TI_BACK, { Scale = 1 })

		local nameLabel = label({
			Font = Enum.Font.GothamBold,
			TextSize = 15,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(12, 10),
			Size = UDim2.new(1, -176, 0, 22),
			Parent = row,
		})
		local subLabel = label({
			TextSize = 11,
			TextColor3 = C.SubText,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(12, 34),
			Size = UDim2.new(1, -176, 0, 18),
			Parent = row,
		})

		local actions = create("Frame", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(150, 30),
			BackgroundTransparency = 1,
			Parent = row,
		})
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = R(6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = actions,
		})
		local chips = { chip(actions, "1", 1, 30), chip(actions, "2", 2, 30) }
		local editBtn = chip(actions, "Edit", 3, 40)
		editBtn.TextSize = 11
		local delBtn = chip(actions, "×", 4, 30)
		delBtn.TextSize = 20

		for slot = 1, 2 do
			chips[slot].Activated:Connect(function()
				if Store.GetSlotSetId(slot) == set.Id then
					Store.AssignSlot(slot, nil)
				else
					Store.AssignSlot(slot, set.Id)
				end
			end)
		end

		editBtn.Activated:Connect(function()
			openEditor("edit", set.Id)
		end)

		-- ลบแบบแตะสองครั้ง กันกดพลาดบนมือถือ
		local function disarm()
			armed = false
			delBtn.Text = "×"
			delBtn.TextSize = 20
			tween(delBtn, TI_FAST, { BackgroundColor3 = C.White, BackgroundTransparency = 0.92 })
		end
		delBtn.Activated:Connect(function()
			if armed then
				local name = latest.Name
				Store.RemoveSet(set.Id)
				showToast(string.format(STR.deleted, name), C.Danger)
				return
			end
			armed = true
			delBtn.Text = "?"
			delBtn.TextSize = 16
			tween(delBtn, TI_FAST, { BackgroundColor3 = C.Danger, BackgroundTransparency = 0 })
			showToast(STR.deleteConfirm, C.Danger)
			task.delay(2.5, function()
				if armed and delBtn.Parent then
					disarm()
				end
			end)
		end)

		local function update(newSet)
			latest = newSet
			nameLabel.Text = newSet.Name
			subLabel.Text = Importer.Summary(newSet)
			for slot = 1, 2 do
				local assigned = Store.GetSlotSetId(slot) == newSet.Id
				local col = slotColor(slot)
				local bg = C.White
				local bgAlpha = 0.92
				local fg = col
				if assigned then
					bg = col
					bgAlpha = 0
					fg = C.White
				end
				tween(chips[slot], TI_FAST, { BackgroundColor3 = bg, BackgroundTransparency = bgAlpha, TextColor3 = fg })
			end
			-- เน้นขอบแถวที่กำลังใช้งานอยู่ ด้วยสีของ Slot นั้น
			local activeSlot = Store.GetActiveSlot()
			if Store.GetSlotSetId(activeSlot) == newSet.Id then
				tween(rowStroke, TI_FAST, { Color = slotColor(activeSlot), Transparency = 0.2 })
			else
				tween(rowStroke, TI_FAST, { Color = C.White, Transparency = 0.92 })
			end
		end

		return { frame = row, update = update }
	end

	------------------------------------------------------------------
	-- Refresh: อัปเดต UI ทุกครั้งที่ Store เปลี่ยน
	------------------------------------------------------------------
	local function refreshList()
		local sets = Store.GetSets()
		local seen = {}
		for index, set in ipairs(sets) do
			seen[set.Id] = true
			local r = rows[set.Id]
			if not r then
				r = buildRow(set)
				rows[set.Id] = r
			end
			r.frame.LayoutOrder = index
			r.update(set)
		end
		for id, r in pairs(rows) do
			if not seen[id] then
				r.frame:Destroy()
				rows[id] = nil
			end
		end
		emptyLabel.Visible = (#sets == 0)
		countLabel.Text = tostring(#sets)
	end

	local function refreshSlotCards()
		local active = Store.GetActiveSlot()
		for i = 1, 2 do
			local card = slotCards[i]
			local set = Store.GetSlotSet(i)
			if set then
				card.name.Text = set.Name
				card.name.TextColor3 = C.Text
				card.hint.Text = Importer.Summary(set)
			else
				card.name.Text = STR.slotEmpty
				card.name.TextColor3 = C.SubText
				card.hint.Text = STR.slotHint
			end
			local isActive = (i == active)
			card.badge.Visible = isActive
			local strokeAlpha = 0.65
			local tintAlpha = 0.92
			if isActive then
				strokeAlpha = 0
				tintAlpha = 0.7
			end
			tween(card.stroke, TI_FAST, { Transparency = strokeAlpha })
			tween(card.tint, TI_FAST, { BackgroundTransparency = tintAlpha })
		end
	end

	local function refreshStatus()
		local slot = Store.GetActiveSlot()
		local set = Store.GetActiveSet()
		local name = STR.slotEmpty
		if set then
			name = set.Name
		end
		statusLabel.Text = "Slot " .. slot .. ": " .. name
		statusLabel.TextColor3 = slotColor(slot)
	end

	local function refreshAll()
		refreshQuick()
		refreshSlotCards()
		refreshList()
		refreshStatus()
	end

	------------------------------------------------------------------
	-- เปิด/ปิดหน้าต่าง (Scale + Fade ด้วย TweenService)
	------------------------------------------------------------------
	local isOpen = false
	local openToken = 0

	local function setOpen(open)
		if open == isOpen then
			return
		end
		isOpen = open
		openToken = openToken + 1
		local token = openToken
		if open then
			layoutWindow()
			root.Visible = true
			rootScale.Scale = 0.9
			tween(rootScale, TI_BACK, { Scale = 1 })
			tween(window, TI_MED, { GroupTransparency = 0 })
			for i, s in ipairs(shadows) do
				tween(s, TI_MED, { BackgroundTransparency = shadowAlpha[i] })
			end
			tween(menuStroke, TI_FAST, { Transparency = 0.3 })
		else
			showView("main")
			tween(rootScale, TI_FAST, { Scale = 0.94 })
			tween(window, TI_FAST, { GroupTransparency = 1 })
			for _, s in ipairs(shadows) do
				tween(s, TI_FAST, { BackgroundTransparency = 1 })
			end
			tween(menuStroke, TI_FAST, { Transparency = 0.82 })
			task.delay(0.2, function()
				if token == openToken and not isOpen then
					root.Visible = false
				end
			end)
		end
	end

	menuBtn.Activated:Connect(function()
		setOpen(not isOpen)
	end)
	closeBtn.Activated:Connect(function()
		setOpen(false)
	end)

	Store.Changed:Connect(refreshAll)
	refreshAll()

	return { Gui = gui, Toast = showToast, SetOpen = setOpen }
end

--====================================================================--
-- 6.5 PERSISTENCE  (บันทึกลงไฟล์ เมื่อ Executor รองรับ writefile / readfile)
--====================================================================--

local Persistence = {}

do
	local FILE_NAME = "AnimationSwitcher_Data.json"
	local saveToken = 0

	function Persistence.Available()
		return type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
	end

	function Persistence.Save()
		if not Persistence.Available() then
			return
		end
		local ok, err = pcall(function()
			writefile(FILE_NAME, HttpService:JSONEncode(Store.Export()))
		end)
		if not ok then
			warn("[AnimationSwitcher] บันทึกไฟล์ไม่สำเร็จ: " .. tostring(err))
		end
	end

	-- คืนค่าจำนวนชุดที่โหลดได้ (0 = ไม่มีข้อมูลเดิม)
	function Persistence.Load()
		if not Persistence.Available() then
			return 0
		end
		local ok, decoded = pcall(function()
			if not isfile(FILE_NAME) then
				return nil
			end
			return HttpService:JSONDecode(readfile(FILE_NAME))
		end)
		if not ok or type(decoded) ~= "table" or type(decoded.Sets) ~= "table" then
			return 0
		end

		-- ตรวจทีละชุด ชุดไหนเสียให้ข้าม ไม่ทำให้ชุดอื่นหายไปด้วย
		local parsedList, mapping = {}, {}
		for i, obj in ipairs(decoded.Sets) do
			if type(obj) == "table" then
				local parsed = Importer.ParseValue(obj)
				if parsed and parsed[1] then
					table.insert(parsedList, parsed[1])
					mapping[i] = #parsedList
				end
			end
		end
		if #parsedList == 0 then
			return 0
		end

		local slotIndexes = {}
		if type(decoded.Slots) == "table" then
			for slot = 1, 2 do
				slotIndexes[slot] = mapping[decoded.Slots[slot]]
			end
		end
		Store.Restore(parsedList, slotIndexes, decoded.Active)
		return #parsedList
	end

	-- บันทึกอัตโนมัติทุกครั้งที่ข้อมูลเปลี่ยน (รอ 0.6 วินาทีเพื่อรวมการเปลี่ยนติดกัน)
	function Persistence.Init()
		if not Persistence.Available() then
			return
		end
		Store.Changed:Connect(function()
			saveToken = saveToken + 1
			local token = saveToken
			task.delay(0.6, function()
				if token == saveToken then
					Persistence.Save()
				end
			end)
		end)
	end
end

--====================================================================--
-- 7. MAIN  (เชื่อมทุกส่วนเข้าด้วยกัน)
--====================================================================--

local ui = UI.Build()

-- แจ้งเตือนจากระบบ Animation (เช่น ไม่พบสคริปต์ Animate) ผ่าน Toast
AnimationSystem.Status:Connect(function(_, message)
	ui.Toast(message, C.Danger)
end)

-- เมื่อชุดที่ใช้งานเปลี่ยน (สลับ Slot / ผูกชุด / แก้ไข / ลบ) ให้ตัวละครเปลี่ยน Animation ตามทันที
Store.Changed:Connect(function()
	AnimationSystem.SetActiveSet(Store.GetActiveSet())
end)

local restoredCount = Persistence.Load()
Persistence.Init()
AnimationSystem.Init()
if restoredCount > 0 then
	ui.Toast(string.format(STR.restored, restoredCount), C.Success)
end

-- รอบถัดไปที่รันสคริปต์ซ้ำ จะเรียกฟังก์ชันนี้เพื่อคืนท่าเดิมและลบ UI เก่า
ENV.__AnimSwitcherCleanup = function()
	AnimationSystem.Shutdown()
	Janitor.Clean()
end
