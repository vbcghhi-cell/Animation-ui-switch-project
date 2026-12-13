--[[
	ANIMATION SWITCHER UI  (LocalScript)
	------------------------------------------------------------------
	ติดตั้งใน Roblox Studio : StarterPlayer > StarterPlayerScripts > Insert Object > LocalScript
	          แล้ววางโค้ดทั้งไฟล์นี้ลงไป (ไม่ต้องใช้ ModuleScript / RemoteEvent)
	ใช้กับ Executor (เช่น Delta) : คัดลอกทั้งไฟล์ไปวางในแท็บสคริปต์ของ Executor แล้วกด Execute
	          - กด Execute ซ้ำได้ ระบบจะลบ UI เก่าและคืนท่าเดิมก่อนสร้างใหม่ ไม่ซ้อนกัน
	          - ถ้า Executor รองรับ writefile/readfile ชุดที่ Import จะถูกบันทึกเป็นไฟล์
	            AnimationSwitcher_Data.json และโหลดกลับให้อัตโนมัติ

	ใช้งาน  : ปุ่มลอยมุมซ้ายบน (ใต้โลโก้ Roblox) 3 ปุ่ม
	          ปุ่มเมนู        = เปิด/ปิดหน้าต่าง Animation Manager (มี Arrange buttons / ตั้งค่า)
	          ปุ่มสีแดง/ฟ้า   = Quick Switch สลับ Slot 1 <-> Slot 2 ทันที
	          ปุ่มวงแหวน      = วงล้ออีโมต (เพิ่มด้วย Asset ID หรือปุ่มแว่นขยายเพื่อค้นหา, หลายหน้า, จัดเรียงได้)

	โครงสร้างไฟล์ (แยกส่วนชัดเจน แก้ทีละส่วนได้):
	  1. CONFIG / STRINGS   สี ขนาด ตำแหน่งปุ่ม และข้อความทั้งหมด
	  2. UTILS              Signal, Tween, ตัวช่วยสร้าง UI
	  3. STORE              ข้อมูลชุด Animation + Slot 1/2 (ไม่รู้จัก UI และ Animation)
	  4. IMPORTER           ตรวจสอบ JSON ก่อน Import / แปลงกลับเป็น JSON ตอนแก้ไข
	  5. ANIMATION SYSTEM   เปลี่ยน Animation ของตัวละคร (ไม่รู้จัก UI)
	  5.5 EMOTE SYSTEM      เล่น/หยุดอีโมตจาก Asset ID (ไม่รู้จัก UI)
	  5.6 CATALOG           ค้นหาอีโมต/ชุดท่าจากแคตตาล็อก Roblox (ต้องใช้ Executor ที่มี request)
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
	MaxEmotes = 96, -- จำนวนอีโมตสูงสุดบนวงล้อ (12 หน้า)
	SearchLimit = 30, -- จำนวนผลลัพธ์ต่อการค้นหา 1 ครั้ง
	-- โฮสต์แคตตาล็อก: ตัวแรกคือของ Roblox ตัวถัดไปใช้สำรองเมื่อเชื่อมต่อตัวแรกไม่ได้
	-- ถ้าไม่ต้องการใช้พร็อกซีของบุคคลที่สาม ให้ลบ "catalog.roproxy.com" ออก
	CatalogHosts = { "catalog.roblox.com", "catalog.roproxy.com" },

	-- หมวด Animation ที่รองรับ ตรงกับโฟลเดอร์ในสคริปต์ Animate ของตัวละคร
	Categories = { "idle", "walk", "run", "jump", "fall", "climb", "swim", "swimidle" },

	Colors = {
		Slot1 = Color3.fromRGB(255, 72, 88), -- แดง = Slot 1
		Slot2 = Color3.fromRGB(64, 148, 255), -- ฟ้า = Slot 2
		Accent = Color3.fromRGB(124, 108, 255), -- โทนหลักของปุ่ม/สวิตช์/อีโมต (ไม่ใช่แดง/ฟ้า)
		AccentDeep = Color3.fromRGB(84, 70, 214),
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
	restored = "โหลดที่บันทึกไว้แล้ว: %d ชุด, %d อีโมต",
	settingsStopMove = "หยุดอีโมตเมื่อเดินหรือกระโดด",
	settingsCloseWheel = "ปิดวงล้อหลังเลือกอีโมต",
	layoutHint = "ลากปุ่มไปวางตามต้องการ แล้วกด Save",
	layoutSaved = "บันทึกตำแหน่งปุ่มแล้ว",
	arrangeHint = "แตะอีโมตที่ต้องการย้าย หรือแตะอีกอันเพื่อสลับที่",
	emoteAddTitle = "เพิ่มอีโมต",
	emoteEditTitle = "แก้ไขอีโมต",
	emoteNamePlaceholder = "ชื่อ (ไม่บังคับ)",
	emoteIdPlaceholder = "วาง Asset ID ของ Animation ได้หลายอัน คั่นด้วย , หรือขึ้นบรรทัดใหม่",
	emoteIdHint = "ใช้ ID ของ Animation เอง (ไม่ใช่เลขหน้า Catalog ของอีโมต) และต้องเป็นท่าที่ Roblox อนุญาตให้ใช้ในเกมนี้",
	emoteLoop = "Loop (เล่นวนจนกว่าจะกดหยุด)",
	emoteAdded = "เพิ่ม %d อีโมตแล้ว",
	emoteSaved = "บันทึกอีโมตแล้ว",
	emoteDeleted = "ลบ \"%s\" แล้ว",
	emoteLimit = "เพิ่มได้สูงสุด %d อีโมต",
	emoteNoChar = "ตัวละครยังไม่พร้อม ลองใหม่อีกครั้ง",
	emoteLoadFail = "เล่น \"%s\" ไม่ได้ Animation โหลดไม่สำเร็จ (ID ผิด หรือไม่มีสิทธิ์ใช้ท่านี้)",
	errEmoteNoId = "ใส่ Asset ID อย่างน้อย 1 ตัว",
	errEmoteBadId = "\"%s\" ไม่ใช่ Asset ID (ต้องมีตัวเลขอย่างน้อย 5 หลัก)",
	errEmoteEditSingle = "โหมดแก้ไขใส่ Asset ID ได้ตัวเดียว",
	browseEmoteTitle = "ค้นหาอีโมต",
	browsePackTitle = "ค้นหาชุดท่า (Animation Pack)",
	browsePlaceholder = "พิมพ์ชื่อ เช่น dance (เว้นว่างเพื่อดูยอดนิยม)",
	browseLoading = "กำลังค้นหา...",
	browseNoResults = "ไม่พบผลลัพธ์ ลองคำอื่น",
	browseCount = "พบ %d รายการ",
	browseNoHttp = "Executor นี้ไม่รองรับ request จึงค้นหาออนไลน์ไม่ได้ ให้ใช้ปุ่ม Import ใส่ Asset ID แทน",
	browseErrHttp = "เชื่อมต่อแคตตาล็อก Roblox ไม่สำเร็จ (รหัส %s)",
	browseRateLimit = "ค้นหาถี่เกินไป รอสักครู่แล้วลองใหม่",
	browseAdded = "เพิ่ม \"%s\" ลงวงล้อแล้ว",
	browseAddedUnresolved = "เพิ่ม \"%s\" แล้ว (แปลงเป็น Animation ID ไม่ได้ จะเล่นด้วย API ของ Roblox ถ้าไม่เล่นให้ลองท่าอื่น)",
	browsePackAdded = "เพิ่มชุด \"%s\" เข้าคลังแล้ว",
	browsePackAssigned = "เพิ่มชุด \"%s\" ลง Slot %d แล้ว",
	browsePackEmpty = "แพ็กนี้ไม่มีท่าที่ระบบรองรับ",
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
	local emotes = {} -- อีโมตเรียงตามลำดับบนวงล้อ
	local emoteCounter = 0
	local settings = {
		StopEmoteOnMove = true,
		CloseWheelOnPlay = true,
		Layout = {}, -- [menu|quick|emote] = { X = สัดส่วนแนวนอน, Y = สัดส่วนแนวตั้ง } ของมุมซ้ายบนปุ่ม
	}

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

	------------------------------------------------------------------
	-- อีโมต: { Id, Name, AssetId, Loop, Speed }
	------------------------------------------------------------------
	local function emoteIndex(id)
		for i, e in ipairs(emotes) do
			if e.Id == id then
				return i
			end
		end
		return nil
	end

	function Store.GetEmotes()
		return emotes
	end

	function Store.GetEmoteIndex(id)
		return emoteIndex(id)
	end

	function Store.GetEmote(id)
		local i = emoteIndex(id)
		if i then
			return emotes[i]
		end
		return nil
	end

	-- เพิ่มหลายอีโมตในครั้งเดียว (list = { {Name, AssetId, Loop, Speed}, ... })
	function Store.AddEmotes(list)
		local created = {}
		for _, item in ipairs(list) do
			emoteCounter = emoteCounter + 1
			local e = {
				Id = "em" .. emoteCounter,
				Name = item.Name,
				AssetId = item.AssetId,
				Loop = item.Loop and true or false,
				Speed = item.Speed or 1,
				Thumb = item.Thumb, -- รูปตัวอย่าง rbxthumb:// (ถ้ามาจากการค้นหา)
				Catalog = item.Catalog and true or false, -- true = ยังเป็น ID ร้านค้า ต้องเล่นด้วย API ทางการ
			}
			table.insert(emotes, e)
			table.insert(created, e)
		end
		Store.Changed:Fire("emotes")
		return created
	end

	function Store.UpdateEmote(id, name, assetId, loop, speed)
		local e = Store.GetEmote(id)
		if not e then
			return nil
		end
		if assetId ~= e.AssetId then
			e.Thumb = nil -- เปลี่ยน ID เอง: รูปและโหมดร้านค้าเดิมใช้ไม่ได้แล้ว
			e.Catalog = false
		end
		e.Name = name
		e.AssetId = assetId
		e.Loop = loop and true or false
		e.Speed = speed or 1
		Store.Changed:Fire("emotes")
		return e
	end

	function Store.RemoveEmote(id)
		local i = emoteIndex(id)
		if not i then
			return false
		end
		table.remove(emotes, i)
		Store.Changed:Fire("emotes")
		return true
	end

	-- ย้ายอีโมตไปตำแหน่งใหม่ (เลื่อนตัวอื่นตาม) คืนค่าตำแหน่งใหม่
	function Store.MoveEmote(id, newIndex)
		local i = emoteIndex(id)
		if not i then
			return nil
		end
		newIndex = math.clamp(newIndex, 1, #emotes)
		if newIndex == i then
			return i
		end
		local e = table.remove(emotes, i)
		table.insert(emotes, newIndex, e)
		Store.Changed:Fire("emotes")
		return newIndex
	end

	function Store.SwapEmotes(idA, idB)
		local a, b = emoteIndex(idA), emoteIndex(idB)
		if not a or not b or a == b then
			return false
		end
		emotes[a], emotes[b] = emotes[b], emotes[a]
		Store.Changed:Fire("emotes")
		return true
	end

	-- โหลดอีโมตที่บันทึกไว้ (list ผ่านการตรวจแล้วโดย Persistence)
	function Store.RestoreEmotes(list)
		emotes = {}
		for _, item in ipairs(list) do
			emoteCounter = emoteCounter + 1
			table.insert(emotes, {
				Id = "em" .. emoteCounter,
				Name = item.Name,
				AssetId = item.AssetId,
				Loop = item.Loop and true or false,
				Speed = item.Speed or 1,
				Thumb = item.Thumb,
				Catalog = item.Catalog and true or false,
			})
		end
		Store.Changed:Fire("emotes")
	end

	------------------------------------------------------------------
	-- ตั้งค่า + ตำแหน่งปุ่มลอย
	------------------------------------------------------------------
	function Store.GetSettings()
		return settings
	end

	function Store.SetSetting(key, value)
		settings[key] = value
		Store.Changed:Fire("settings")
	end

	function Store.SetLayouts(map)
		settings.Layout = map
		Store.Changed:Fire("settings")
	end

	function Store.RestoreSettings(saved)
		if type(saved) ~= "table" then
			return
		end
		if type(saved.StopEmoteOnMove) == "boolean" then
			settings.StopEmoteOnMove = saved.StopEmoteOnMove
		end
		if type(saved.CloseWheelOnPlay) == "boolean" then
			settings.CloseWheelOnPlay = saved.CloseWheelOnPlay
		end
		local layout = {}
		if type(saved.Layout) == "table" then
			for _, key in ipairs({ "menu", "quick", "emote" }) do
				local l = saved.Layout[key]
				if type(l) == "table" and type(l.X) == "number" and type(l.Y) == "number" then
					layout[key] = { X = math.clamp(l.X, 0, 1), Y = math.clamp(l.Y, 0, 1) }
				end
			end
		end
		settings.Layout = layout
		Store.Changed:Fire("settings")
	end

	-- ข้อมูลสำหรับบันทึกลงไฟล์ (เก็บ Animation ID เป็นข้อความ กันเลขยาวเพี้ยน)
	function Store.Export()
		local out = { Version = 2, Active = activeSlot, Slots = { 0, 0 }, Sets = {}, Emotes = {} }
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
		for i, e in ipairs(emotes) do
			out.Emotes[i] = {
				Name = e.Name,
				AssetId = string.format("%.0f", e.AssetId),
				Loop = e.Loop,
				Speed = e.Speed,
				Thumb = e.Thumb,
				Catalog = e.Catalog,
			}
		end
		out.Settings = {
			StopEmoteOnMove = settings.StopEmoteOnMove,
			CloseWheelOnPlay = settings.CloseWheelOnPlay,
			Layout = settings.Layout,
		}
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

	-- ดึง Asset ID จากข้อความ: เลขล้วน, rbxassetid://123 หรือลิงก์ที่มีเลข ID (อย่างน้อย 5 หลัก)
	function Importer.ExtractAssetId(token)
		if type(token) == "number" then
			return parseAssetId(token)
		end
		if type(token) ~= "string" then
			return nil
		end
		local digits = token:match("%d%d%d%d%d+")
		local n = digits and tonumber(digits)
		if n and n > 0 then
			return n
		end
		return nil
	end

	-- แยกข้อความที่วางหลายบรรทัด/คั่นด้วย , ; หรือช่องว่าง เป็นรายการ Asset ID
	-- คืนค่า (รายการ, nil) หรือ (nil, ข้อความที่อ่านไม่ได้)
	function Importer.ParseIdList(text)
		local ids = {}
		for token in tostring(text):gmatch("[^%s,;]+") do
			local id = Importer.ExtractAssetId(token)
			if not id then
				return nil, token
			end
			table.insert(ids, id)
		end
		return ids, nil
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
-- 5.5 EMOTE SYSTEM  (เล่นอีโมตจาก Asset ID ไม่รู้จัก UI)
--====================================================================--
-- เล่นด้วย AnimationTrack ลำดับความสำคัญ Action ซึ่งทับท่าเดินมาตรฐาน
--   * กดอีโมตเดิมซ้ำ = หยุด
--   * เดิน/กระโดด = หยุด (ปิดได้ในตั้งค่า)   * Respawn/ตาย = หยุด
--   * ถ้า Animation โหลดไม่ได้ (ID ผิด/ไม่มีสิทธิ์) จะแจ้งเตือนและหยุดให้เอง

local EmoteSystem = {}

do
	local current = nil -- { id, track, anim, conns }

	EmoteSystem.State = Signal.new() -- Fire(emoteId หรือ nil) เมื่อเริ่ม/หยุดเล่น
	EmoteSystem.Status = Signal.new() -- Fire(ข้อความ) แจ้งปัญหา

	local function getHumanoid()
		local char = LocalPlayer.Character
		if not char then
			return nil
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			return hum
		end
		return nil
	end

	local function cleanup(c)
		for _, conn in ipairs(c.conns) do
			conn:Disconnect()
		end
		pcall(function()
			c.track:Stop(0.2)
		end)
		task.delay(0.4, function()
			pcall(function()
				c.track:Destroy()
			end)
		end)
	end

	function EmoteSystem.GetPlayingId()
		if current then
			return current.id
		end
		return nil
	end

	function EmoteSystem.Stop()
		if not current then
			return
		end
		local c = current
		current = nil
		cleanup(c)
		EmoteSystem.State:Fire(nil)
	end

	-- คืนค่า true ถ้าเริ่มเล่น/สลับหยุดสำเร็จ
	function EmoteSystem.Play(emote)
		if current and current.id == emote.Id then
			EmoteSystem.Stop()
			return true
		end
		EmoteSystem.Stop()

		local hum = getHumanoid()
		if not hum then
			EmoteSystem.Status:Fire(STR.emoteNoChar)
			return false
		end

		local track = nil
		local anim = nil
		local alreadyPlaying = false

		-- อีโมตจากร้านค้าที่แปลงเป็น Animation ID ไม่ได้: ลองใช้ API ทางการของ Roblox ก่อน
		if emote.Catalog then
			local ok, a, b = pcall(function()
				return hum:PlayEmoteAndGetAnimTrackById(emote.AssetId)
			end)
			if ok then
				if typeof(a) == "Instance" then
					track = a
				elseif typeof(b) == "Instance" then
					track = b
				end
				if track then
					alreadyPlaying = true
				end
			end
		end

		if not track then
			anim = Instance.new("Animation")
			anim.AnimationId = "rbxassetid://" .. string.format("%.0f", emote.AssetId)
			local loader = hum:FindFirstChildOfClass("Animator") or hum
			local ok, loaded = pcall(function()
				return loader:LoadAnimation(anim)
			end)
			if not ok or not loaded then
				EmoteSystem.Status:Fire(string.format(STR.emoteLoadFail, emote.Name))
				return false
			end
			track = loaded
		end

		track.Priority = Enum.AnimationPriority.Action
		track.Looped = emote.Loop and true or false

		local c = { id = emote.Id, track = track, anim = anim, conns = {} }
		current = c
		if alreadyPlaying then
			pcall(function()
				track:AdjustSpeed(emote.Speed or 1)
			end)
		else
			track:Play(0.2, 1, emote.Speed or 1)
		end
		EmoteSystem.State:Fire(emote.Id)

		-- จบเองตามธรรมชาติ (ไม่วนซ้ำ)
		table.insert(
			c.conns,
			track.Stopped:Connect(function()
				if current == c then
					current = nil
					cleanup(c)
					EmoteSystem.State:Fire(nil)
				end
			end)
		)
		-- เดิน/กระโดดแล้วหยุด เหมือนอีโมตของ Roblox
		table.insert(
			c.conns,
			hum:GetPropertyChangedSignal("MoveDirection"):Connect(function()
				if Store.GetSettings().StopEmoteOnMove and hum.MoveDirection.Magnitude > 0.1 then
					EmoteSystem.Stop()
				end
			end)
		)
		table.insert(
			c.conns,
			hum.StateChanged:Connect(function(_, newState)
				if Store.GetSettings().StopEmoteOnMove and newState == Enum.HumanoidStateType.Jumping then
					EmoteSystem.Stop()
				end
			end)
		)
		table.insert(
			c.conns,
			hum.Died:Connect(function()
				EmoteSystem.Stop()
			end)
		)

		-- ตรวจว่า Animation โหลดสำเร็จจริง (Length จะเป็น 0 ถ้าโหลดไม่ได้)
		task.spawn(function()
			local waited = 0
			while current == c and track.Length == 0 and waited < 4 do
				task.wait(0.1)
				waited = waited + 0.1
			end
			if current == c and track.Length == 0 then
				EmoteSystem.Stop()
				EmoteSystem.Status:Fire(string.format(STR.emoteLoadFail, emote.Name))
			end
		end)
		return true
	end

	function EmoteSystem.Init()
		Janitor.Add(LocalPlayer.CharacterAdded:Connect(function()
			EmoteSystem.Stop()
		end))
		Janitor.Add(LocalPlayer.CharacterRemoving:Connect(function()
			EmoteSystem.Stop()
		end))
	end
end

--====================================================================--
-- 5.6 CATALOG  (ค้นหาอีโมต / ชุดท่าจากแคตตาล็อก Roblox ผ่าน request ของ Executor)
--====================================================================--
-- ใช้ได้เฉพาะ Executor ที่มี request / http_request / syn.request หรือ game:HttpGet
-- (Roblox Studio และ LocalScript ปกติยิง HTTP ไปโดเมนของ Roblox เองไม่ได้)
--   * ค้นหา:   /v1/search/items/details  (ชื่อ, รูปตัวอย่างจาก rbxthumb:// ไม่ต้องโหลดผ่าน HTTP)
--   * ชุดท่า:  อ่านรายการท่าในแพ็ก แล้วจัดเข้าหมวด idle/walk/run/jump/fall/climb/swim/swimidle
--   * อีโมต:   แปลง ID ร้านค้าเป็น Animation ID ด้วย game:GetObjects (ถ้าแปลงไม่ได้ จะเล่นผ่าน
--              Humanoid:PlayEmoteAndGetAnimTrackById แทน)

local Catalog = {}

do
	local lastCall = 0

	local function findRequest()
		if type(request) == "function" then
			return request
		end
		if type(http_request) == "function" then
			return http_request
		end
		if type(syn) == "table" and type(syn.request) == "function" then
			return syn.request
		end
		if type(http) == "table" and type(http.request) == "function" then
			return http.request
		end
		if type(fluxus) == "table" and type(fluxus.request) == "function" then
			return fluxus.request
		end
		return nil
	end

	local function hasHttpGet()
		local ok, fn = pcall(function()
			return game.HttpGet
		end)
		return ok and fn ~= nil
	end

	function Catalog.Available()
		return findRequest() ~= nil or hasHttpGet()
	end

	-- แปลงเลข ID เป็นข้อความโดยไม่ให้กลายเป็นรูป 1e+14
	function Catalog.IdStr(n)
		return string.format("%.0f", n)
	end

	-- GET คืนค่า (status code, body) ; code = 0 ถ้าเชื่อมต่อไม่ได้
	local function rawGet(url)
		local gap = 0.4 - (os.clock() - lastCall) -- กันยิงถี่เกินจนโดนจำกัดอัตรา
		if gap > 0 then
			task.wait(gap)
		end
		lastCall = os.clock()

		local req = findRequest()
		if req then
			local ok, res = pcall(req, {
				Url = url,
				Method = "GET",
				Headers = { ["Accept"] = "application/json" },
			})
			if ok and type(res) == "table" then
				local code = tonumber(res.StatusCode or res.status_code)
				if not code then
					code = res.Success and 200 or 0
				end
				return code, res.Body or res.body
			end
		end
		if hasHttpGet() then
			local ok, body = pcall(function()
				return game:HttpGet(url, true)
			end)
			if ok and type(body) == "string" then
				return 200, body
			end
		end
		return 0, nil
	end

	local function buildQuery(params)
		local parts = {}
		for k, v in pairs(params) do
			table.insert(parts, k .. "=" .. HttpService:UrlEncode(tostring(v)))
		end
		table.sort(parts)
		return table.concat(parts, "&")
	end

	-- คืนค่า (ตาราง JSON, 200) หรือ (nil, รหัสผิดพลาด) ; ลองโฮสต์สำรองถ้าโฮสต์แรกเชื่อมต่อไม่ได้
	local function getJson(path, params)
		local lastCode = 0
		for _, host in ipairs(CONFIG.CatalogHosts) do
			local url = "https://" .. host .. path
			if params then
				url = url .. "?" .. buildQuery(params)
			end
			local code, body = rawGet(url)
			if code == 200 and type(body) == "string" then
				local ok, decoded = pcall(function()
					return HttpService:JSONDecode(body)
				end)
				if ok and type(decoded) == "table" then
					return decoded, 200
				end
				lastCode = -1
			elseif code == 429 then
				return nil, 429
			elseif code == 400 then
				return nil, 400 -- พารามิเตอร์ไม่ถูกต้อง ให้ผู้เรียกลองรูปแบบถัดไป
			else
				lastCode = code
			end
		end
		return nil, lastCode
	end

	local function normalize(entry, kind, variantIndex)
		if type(entry) ~= "table" then
			return nil
		end
		local id = tonumber(entry.id)
		if not id then
			return nil
		end
		local name = tostring(entry.name or ("Item " .. Catalog.IdStr(id)))
		if kind == "emote" then
			if entry.itemType ~= nil and entry.itemType ~= "Asset" then
				return nil
			end
			if entry.assetType ~= nil and entry.assetType ~= 61 then -- 61 = EmoteAnimation
				return nil
			end
			return {
				id = id,
				kind = kind,
				name = name,
				creator = entry.creatorName,
				thumb = "rbxthumb://type=Asset&id=" .. Catalog.IdStr(id) .. "&w=150&h=150",
			}
		end
		if entry.itemType ~= nil and entry.itemType ~= "Bundle" then
			return nil
		end
		-- ถ้าต้องใช้รูปแบบค้นหาสำรอง (กรองหมวดไม่ได้) ให้คัดเฉพาะชื่อที่ดูเป็นชุดท่า
		if variantIndex > 1 then
			local lower = name:lower()
			if not (lower:find("animation") or lower:find("pack")) then
				return nil
			end
		end
		return {
			id = id,
			kind = kind,
			name = name,
			creator = entry.creatorName,
			thumb = "rbxthumb://type=BundleThumbnail&id=" .. Catalog.IdStr(id) .. "&w=150&h=150",
			bundledItems = entry.bundledItems,
		}
	end

	-- kind = "emote" | "bundle" ; keyword ว่าง = ดูรายการยอดนิยม
	-- คืนค่า (รายการ, cursorหน้าถัดไป, nil) หรือ (nil, nil, ข้อความ error)
	function Catalog.Search(kind, keyword, cursor)
		local variants
		if kind == "emote" then
			variants = { { Subcategory = "EmoteAnimations" }, { Category = "AvatarAnimations" }, {} }
		else
			variants = { { Subcategory = "AnimationBundles" }, { Category = "AvatarAnimations" }, {} }
		end
		local lastCode = 0
		for vi, variant in ipairs(variants) do
			local params = { Limit = CONFIG.SearchLimit }
			for k, v in pairs(variant) do
				params[k] = v
			end
			if keyword ~= "" then
				params.Keyword = keyword
			end
			if cursor then
				params.Cursor = cursor
			end
			local data, code = getJson("/v1/search/items/details", params)
			if data and type(data.data) == "table" then
				local items = {}
				for _, entry in ipairs(data.data) do
					local item = normalize(entry, kind, vi)
					if item then
						table.insert(items, item)
					end
				end
				local nextCursor = data.nextPageCursor
				if type(nextCursor) ~= "string" then
					nextCursor = nil
				end
				return items, nextCursor, nil
			end
			lastCode = code
			if code == 429 then
				return nil, nil, STR.browseRateLimit
			end
		end
		return nil, nil, string.format(STR.browseErrHttp, tostring(lastCode))
	end

	-- จัดรายการท่าในแพ็กเข้าหมวดของระบบ (ชื่อท่า -> หมวด)
	local PATTERNS = {
		{ "swimidle", "%f[%a]swim%s*idle" },
		{ "swim", "%f[%a]swim" },
		{ "climb", "%f[%a]climb" },
		{ "fall", "%f[%a]fall" },
		{ "idle", "%f[%a]idle" },
		{ "jump", "%f[%a]jump" },
		{ "run", "%f[%a]run" },
		{ "walk", "%f[%a]walk" },
	}
	local ANIM_NAMES = {
		walk = "WalkAnim",
		run = "RunAnim",
		jump = "JumpAnim",
		fall = "FallAnim",
		climb = "ClimbAnim",
		swim = "Swim",
		swimidle = "SwimIdle",
	}

	local function extractSet(list)
		if type(list) ~= "table" then
			return nil
		end
		local data = {}
		local idleIds = {}
		for _, entry in ipairs(list) do
			if type(entry) == "table" and (entry.type == nil or entry.type == "Asset") then
				local id = tonumber(entry.id)
				local name = string.lower(tostring(entry.name or ""))
				if id then
					for _, pat in ipairs(PATTERNS) do
						if name:find(pat[2]) then
							if pat[1] == "idle" then
								table.insert(idleIds, id)
							elseif not data[pat[1]] then
								data[pat[1]] = { [ANIM_NAMES[pat[1]]] = id }
							end
							break
						end
					end
				end
			end
		end
		if #idleIds > 0 then
			data.idle = { Animation1 = idleIds[1], Animation2 = idleIds[2] or idleIds[1] }
		end
		if next(data) == nil then
			return nil
		end
		return data
	end

	-- แปลงแพ็กท่าเป็นข้อมูลชุด Animation คืนค่า (data, nil) หรือ (nil, ข้อความ error)
	function Catalog.GetBundleData(item)
		local data = extractSet(item.bundledItems)
		if data then
			return data, nil
		end
		local detail, code = getJson("/v1/bundles/" .. Catalog.IdStr(item.id) .. "/details", nil)
		if not detail then
			return nil, string.format(STR.browseErrHttp, tostring(code))
		end
		data = extractSet(detail.items)
		if not data then
			return nil, STR.browsePackEmpty
		end
		return data, nil
	end

	local function destroyAll(objs)
		pcall(function()
			for _, o in ipairs(objs) do
				o:Destroy()
			end
		end)
	end

	local function findAnimationId(objs)
		for _, o in ipairs(objs) do
			local anim = nil
			if o:IsA("Animation") then
				anim = o
			else
				anim = o:FindFirstChildWhichIsA("Animation", true)
			end
			if anim then
				local n = Importer.ExtractAssetId(anim.AnimationId)
				if n then
					return n
				end
			end
		end
		return nil
	end

	-- แปลง ID อีโมตจากร้านค้าเป็น Animation ID จริง (nil = แปลงไม่ได้)
	function Catalog.ResolveEmote(id)
		local uri = "rbxassetid://" .. Catalog.IdStr(id)
		local ok, objs = pcall(function()
			return game:GetObjects(uri)
		end)
		if ok and type(objs) == "table" then
			local n = findAnimationId(objs)
			destroyAll(objs)
			if n then
				return n
			end
		end
		local ok2, model = pcall(function()
			return game:GetService("InsertService"):LoadAsset(id)
		end)
		if ok2 and typeof(model) == "Instance" then
			local n = findAnimationId({ model })
			destroyAll({ model })
			if n then
				return n
			end
		end
		return nil
	end
end

--====================================================================--
-- UI KIT  (ชิ้นส่วน UI ที่ใช้ซ้ำหลายหน้าจอ)
--====================================================================--

-- ตำแหน่งเริ่มต้นของปุ่มลอยลำดับที่ index (เรียงแนวนอนจากมุมซ้ายบน)
local function defaultButtonPosition(index)
	return UDim2.fromOffset(
		CONFIG.ButtonOffset.X + (index - 1) * (CONFIG.ButtonSize + CONFIG.ButtonGap),
		CONFIG.ButtonOffset.Y
	)
end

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

-- ปุ่มหลัก (ไล่เฉดโทน Accent)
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
	gradient(btn, C.Accent, C.AccentDeep, 20)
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

-- ปุ่มรอง (กระจกโปร่ง)
local function ghostButton(parent, text, props)
	local p = {
		Text = text,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = C.Text,
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.92,
		Parent = parent,
	}
	for k, v in pairs(props or {}) do
		p[k] = v
	end
	local btn = create("TextButton", p)
	corner(btn, R(14))
	stroke(btn, C.White, 0.9, 1)
	makePressable(btn, btn, 0.96)
	return btn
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

-- แถวสวิตช์เปิด/ปิด: คืนค่า { Row, Set(v), Get() } onChange(ค่าใหม่) ถูกเรียกเมื่อผู้ใช้แตะ
local function toggleRow(parent, text, order, onChange)
	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.3,
		LayoutOrder = order,
		Parent = parent,
	})
	corner(row, R(14))
	label({
		Text = text,
		TextSize = 13,
		TextWrapped = true,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -78, 1, 0),
		Parent = row,
	})
	local track = create("TextButton", {
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(46, 26),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.85,
		Parent = row,
	})
	corner(track, CIRCLE)
	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = C.White,
		Parent = track,
	})
	corner(knob, CIRCLE)
	makePressable(track, track, 0.94)

	local state = false
	local api = { Row = row }
	function api.Set(value)
		state = value and true or false
		if state then
			tween(track, TI_FAST, { BackgroundColor3 = C.Accent, BackgroundTransparency = 0 })
			tween(knob, TI_FAST, { Position = UDim2.new(1, -23, 0.5, 0) })
		else
			tween(track, TI_FAST, { BackgroundColor3 = C.White, BackgroundTransparency = 0.85 })
			tween(knob, TI_FAST, { Position = UDim2.new(0, 3, 0.5, 0) })
		end
	end
	function api.Get()
		return state
	end
	track.Activated:Connect(function()
		if onChange then
			onChange(not state)
		end
	end)
	return api
end

--====================================================================--
-- 6. UI  (อ่าน/เขียนข้อมูลผ่าน Store เท่านั้น ไม่แตะ Animation โดยตรง)
--====================================================================--

local UI = {}

--------------------------------------------------------------------
-- โหมดจัดตำแหน่งปุ่มลอย: ลากปุ่มได้ แล้วกด Save / Cancel / Reset
--------------------------------------------------------------------
function UI.BuildLayoutEditor(ctx)
	local gui = ctx.gui
	local floating = ctx.floating
	local S = CONFIG.ButtonSize
	local editing = false
	local activeDrag = nil
	local ctl = {}

	local function pixelPos(pos)
		local v = gui.AbsoluteSize
		return Vector2.new(pos.X.Scale * v.X + pos.X.Offset, pos.Y.Scale * v.Y + pos.Y.Offset)
	end

	local function clampPixel(p)
		local v = gui.AbsoluteSize
		if v.X < 10 or v.Y < 10 then
			return p
		end
		return Vector2.new(math.clamp(p.X, 0, math.max(0, v.X - S)), math.clamp(p.Y, 0, math.max(0, v.Y - S)))
	end

	function ctl.IsEditing()
		return editing
	end

	-- วางปุ่มตามที่บันทึกไว้ (ถ้าไม่มีใช้ตำแหน่งเริ่มต้น) ตำแหน่งที่บันทึกเป็นสัดส่วนของหน้าจอ
	function ctl.Apply(animated)
		local layout = Store.GetSettings().Layout
		local v = gui.AbsoluteSize
		for _, f in ipairs(floating) do
			local pos = defaultButtonPosition(f.index)
			local saved = layout[f.name]
			if saved and v.X > 10 and v.Y > 10 then
				local px = clampPixel(Vector2.new(saved.X * v.X, saved.Y * v.Y))
				pos = UDim2.fromOffset(px.X, px.Y)
			end
			if animated then
				tween(f.btn, TI_MED, { Position = pos })
			else
				f.btn.Position = pos
			end
		end
	end

	-- แถบควบคุมด้านล่างจอ
	local bar = create("Frame", {
		Name = "LayoutBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(300, 98),
		BackgroundColor3 = C.Window,
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 60,
		Parent = gui,
	})
	corner(bar, R(20))
	stroke(bar, C.White, 0.8, 1.2)
	label({
		Text = STR.layoutHint,
		TextSize = 13,
		TextColor3 = C.SubText,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(12, 10),
		Size = UDim2.new(1, -24, 0, 20),
		Parent = bar,
	})
	local row = create("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 40),
		Size = UDim2.new(1, -24, 0, 46),
		Parent = bar,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = R(8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = row,
	})
	local resetBtn = ghostButton(row, "Reset", { Size = UDim2.fromOffset(76, 46), LayoutOrder = 1 })
	local cancelBtn = ghostButton(row, "Cancel", { Size = UDim2.fromOffset(76, 46), LayoutOrder = 2 })
	local saveBtn = primaryButton(row, "Save", { Size = UDim2.fromOffset(108, 46), LayoutOrder = 3 })

	local function commit()
		local v = gui.AbsoluteSize
		local map = {}
		for _, f in ipairs(floating) do
			local p = pixelPos(f.btn.Position)
			map[f.name] = { X = p.X / v.X, Y = p.Y / v.Y }
		end
		Store.SetLayouts(map)
	end

	local function finish(save)
		if not editing then
			return
		end
		editing = false
		activeDrag = nil
		if save then
			commit()
			ctx.toast(STR.layoutSaved, C.Success)
		else
			ctl.Apply(true)
		end
		tween(bar, TI_MED, { Position = UDim2.new(0.5, 0, 1, 130) })
		task.delay(0.3, function()
			if not editing then
				bar.Visible = false
			end
		end)
		ctx.restoreStrokes()
	end

	function ctl.Start()
		if editing then
			return
		end
		editing = true
		ctx.closeAll()
		bar.Visible = true
		bar.Position = UDim2.new(0.5, 0, 1, 130)
		tween(bar, TI_MED, { Position = UDim2.new(0.5, 0, 1, -24) })
		-- ขอบปุ่มกะพริบเบาๆ ให้รู้ว่าลากได้
		task.spawn(function()
			local grow = true
			while editing do
				for _, f in ipairs(floating) do
					local thick = 1.2
					local alpha = 0.5
					if grow then
						thick = 3
						alpha = 0.05
					end
					f.stroke.Color = C.Accent
					tween(f.stroke, TweenInfo.new(0.6, Enum.EasingStyle.Sine), { Thickness = thick, Transparency = alpha })
				end
				grow = not grow
				task.wait(0.6)
			end
		end)
	end

	resetBtn.Activated:Connect(function()
		for _, f in ipairs(floating) do
			tween(f.btn, TI_MED, { Position = defaultButtonPosition(f.index) })
		end
	end)
	cancelBtn.Activated:Connect(function()
		finish(false)
	end)
	saveBtn.Activated:Connect(function()
		finish(true)
	end)

	-- ลากปุ่ม (เฉพาะตอนอยู่ในโหมดจัดตำแหน่ง) รองรับเมาส์และสัมผัส
	for _, f in ipairs(floating) do
		f.btn.InputBegan:Connect(function(input)
			if editing and isPointer(input) then
				activeDrag = { f = f, input = input, start = input.Position, startPx = pixelPos(f.btn.Position) }
				input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End and activeDrag and activeDrag.input == input then
						activeDrag = nil
					end
				end)
			end
		end)
	end
	Janitor.Add(UserInputService.InputChanged:Connect(function(input)
		if not (editing and activeDrag) then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or (t == Enum.UserInputType.Touch and input == activeDrag.input) then
			local d = input.Position - activeDrag.start
			local p = clampPixel(activeDrag.startPx + Vector2.new(d.X, d.Y))
			activeDrag.f.btn.Position = UDim2.fromOffset(p.X, p.Y)
		end
	end))

	return ctl
end

--------------------------------------------------------------------
-- วงล้ออีโมต: 8 ช่องต่อหน้า, ปุ่ม Import ตรงกลาง, เปลี่ยนหน้า, จัดเรียง, เพิ่ม/แก้ไข/ลบ
--------------------------------------------------------------------
function UI.BuildEmotes(ctx)
	local gui = ctx.gui
	local showToast = ctx.toast
	local emoteBtn = ctx.emoteBtn
	local emoteStroke = ctx.emoteStroke

	local PER_PAGE = 8
	local MAX_EMOTES = CONFIG.MaxEmotes
	local SPEEDS = { 0.5, 0.75, 1, 1.25, 1.5, 2 }

	local ctl = {}
	local isOpen = false
	local page = 1
	local arrange = false
	local selectedId = nil
	local playingId = EmoteSystem.GetPlayingId()
	local bubbleTextSize = 11
	local delArmed = false

	local formMode = "add"
	local formEditId = nil
	local formLoop = false
	local formSpeedIdx = 3

	local refresh, openForm, closeForm

	------------------------------------------------------------------
	-- โครงหลัก: Overlay > Backdrop + Group(CanvasGroup) > Disc > วงแหวน/ช่อง/ปุ่มกลาง
	------------------------------------------------------------------
	local overlay = create("Frame", {
		Name = "EmoteOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
		Parent = gui,
	})
	local backdrop = create("TextButton", {
		Name = "Backdrop",
		Text = "",
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Black,
		BackgroundTransparency = 1,
		Parent = overlay,
	})
	local group = create("CanvasGroup", {
		Name = "WheelGroup",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(300, 412),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Parent = overlay,
	})
	local groupScale = create("UIScale", { Scale = 0.85, Parent = group })

	local disc = create("Frame", {
		Name = "Disc",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(300, 300),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.06,
		Parent = group,
	})
	corner(disc, CIRCLE)
	gradient(disc, C.WindowTop, C.Window, 90)
	stroke(disc, C.White, 0.7, 1.5)

	-- วงแหวนบางๆ ผ่านกลางช่อง ให้ดูเป็นวงล้อ
	local ring = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(200, 200),
		BackgroundTransparency = 1,
		Parent = disc,
	})
	corner(ring, CIRCLE)
	stroke(ring, C.White, 0.93, 1)

	local pageCount = function()
		return math.max(1, math.ceil(#Store.GetEmotes() / PER_PAGE))
	end

	local bubbles = {}
	for i = 1, PER_PAGE do
		local b = create("TextButton", {
			Name = "Slot" .. i,
			Text = "",
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(150, 150),
			Size = UDim2.fromOffset(60, 60),
			BackgroundColor3 = C.Panel,
			BackgroundTransparency = 0.2,
			Parent = disc,
		})
		corner(b, CIRCLE)
		local st = stroke(b, C.White, 0.88, 1.5)
		-- รูปตัวอย่างอีโมต (เฉพาะที่เพิ่มจากการค้นหา)
		local img = create("ImageLabel", {
			BackgroundTransparency = 1,
			Image = "",
			ScaleType = Enum.ScaleType.Crop,
			ImageTransparency = 0.05,
			Size = UDim2.fromScale(1, 1),
			Visible = false,
			Parent = b,
		})
		corner(img, CIRCLE)
		local num = label({
			Text = tostring(i),
			Font = Enum.Font.GothamBold,
			TextSize = 10,
			TextColor3 = C.SubText,
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.new(0, 0, 0, 6),
			Size = UDim2.new(1, 0, 0, 12),
			Parent = b,
		})
		local nameLbl = label({
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Center,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.56),
			Size = UDim2.fromScale(0.86, 0.5),
			TextStrokeColor3 = C.Black,
			TextStrokeTransparency = 1,
			Parent = b,
		})
		makePressable(b, b, 0.92)
		bubbles[i] = { btn = b, stroke = st, num = num, name = nameLbl, img = img }
	end

	-- ปุ่มกลางวง: Import (เพิ่มอีโมตด้วย Asset ID)
	local hub = create("TextButton", {
		Name = "Import",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(90, 90),
		BackgroundColor3 = C.White,
		Parent = disc,
	})
	corner(hub, CIRCLE)
	gradient(hub, C.Accent, C.AccentDeep, 45)
	for _, size in ipairs({ Vector2.new(24, 4), Vector2.new(4, 24) }) do
		local bar = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.4),
			Size = UDim2.fromOffset(size.X, size.Y),
			BackgroundColor3 = C.White,
			BorderSizePixel = 0,
			Parent = hub,
		})
		corner(bar, CIRCLE)
	end
	label({
		Text = "Import",
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.64),
		Size = UDim2.new(1, 0, 0, 16),
		Parent = hub,
	})
	makePressable(hub, hub, 0.92)

	-- ปุ่มค้นหา (มุมขวาบนของกลุ่ม) เปิดหน้าค้นหาอีโมตจากแคตตาล็อก Roblox
	local searchOpenBtn = create("TextButton", {
		Name = "Search",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(40, 40),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.1,
		Parent = group,
	})
	corner(searchOpenBtn, CIRCLE)
	stroke(searchOpenBtn, C.White, 0.8, 1.2)
	local lens = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.45, 0.45),
		Size = UDim2.fromOffset(15, 15),
		BackgroundTransparency = 1,
		Parent = searchOpenBtn,
	})
	corner(lens, CIRCLE)
	stroke(lens, C.White, 0, 2)
	local handle = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.68, 0.68),
		Size = UDim2.fromOffset(9, 2.5),
		Rotation = 45,
		BackgroundColor3 = C.White,
		BorderSizePixel = 0,
		Parent = searchOpenBtn,
	})
	corner(handle, CIRCLE)
	makePressable(searchOpenBtn, searchOpenBtn, 0.9)
	searchOpenBtn.Activated:Connect(function()
		if ctx.openBrowser then
			ctx.openBrowser("emote")
		end
	end)

	------------------------------------------------------------------
	-- แถบเปลี่ยนหน้า + Arrange + Stop (ใต้วงล้อ)
	------------------------------------------------------------------
	local navBar = create("Frame", {
		Name = "NavBar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 312),
		Size = UDim2.fromOffset(290, 46),
		BackgroundColor3 = C.Window,
		BackgroundTransparency = 0.1,
		Parent = group,
	})
	corner(navBar, CIRCLE)
	stroke(navBar, C.White, 0.8, 1.2)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = R(6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = navBar,
	})
	local prevBtn = chip(navBar, "<", 1, 34)
	local pageLabel = label({
		Text = "1 / 1",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromOffset(46, 30),
		LayoutOrder = 2,
		Parent = navBar,
	})
	local nextBtn = chip(navBar, ">", 3, 34)
	create("Frame", {
		Size = UDim2.fromOffset(1, 20),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
		LayoutOrder = 4,
		Parent = navBar,
	})
	local arrangeBtn = chip(navBar, "Arrange", 5, 72)
	arrangeBtn.TextSize = 12
	local stopBtn = chip(navBar, "Stop", 6, 54)
	stopBtn.TextSize = 12

	-- แถบจัดเรียง (แสดงเมื่อเปิด Arrange)
	local actionBar = create("Frame", {
		Name = "ActionBar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 366),
		Size = UDim2.fromOffset(290, 46),
		BackgroundColor3 = C.Window,
		BackgroundTransparency = 0.1,
		Visible = false,
		Parent = group,
	})
	corner(actionBar, CIRCLE)
	stroke(actionBar, C.White, 0.8, 1.2)
	local hintLabel = label({
		Text = STR.arrangeHint,
		TextSize = 12,
		TextColor3 = C.SubText,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		Parent = actionBar,
	})
	local actionChips = create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Parent = actionBar,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = R(6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = actionChips,
	})
	local earlierBtn = chip(actionChips, "<", 1, 34)
	local laterBtn = chip(actionChips, ">", 2, 34)
	local topBtn = chip(actionChips, "Top", 3, 52)
	local editBtn = chip(actionChips, "Edit", 4, 52)
	local delBtn = chip(actionChips, "×", 5, 40)
	delBtn.TextSize = 20

	------------------------------------------------------------------
	-- ฟอร์มเพิ่ม/แก้ไขอีโมต (ใส่ Asset ID)
	------------------------------------------------------------------
	local formWrap = create("TextButton", {
		Name = "FormWrap",
		Text = "",
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Black,
		BackgroundTransparency = 0.4,
		Visible = false,
		ZIndex = 25,
		Parent = overlay,
	})
	local form = create("Frame", {
		Name = "Form",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.fromOffset(340, 380),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.04,
		Parent = formWrap,
	})
	corner(form, R(20))
	gradient(form, C.WindowTop, C.Window, 90)
	stroke(form, C.White, 0.7, 1.2)
	local formScale = create("UIScale", { Parent = form })
	local formScroll = scroller("FormScroll", form)
	padding(formScroll, 14, 14, 14, 14)
	create("UIListLayout", { Padding = R(8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = formScroll })

	local fHeader = create("Frame", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Parent = formScroll,
	})
	local formTitle = label({
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		Size = UDim2.new(1, -40, 1, 0),
		Parent = fHeader,
	})
	local formClose = chip(fHeader, "×", 1, 30)
	formClose.TextSize = 18
	formClose.AnchorPoint = Vector2.new(1, 0.5)
	formClose.Position = UDim2.new(1, 0, 0.5, 0)

	label({
		Text = "Name",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.SubText,
		Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = 2,
		Parent = formScroll,
	})
	local nameBox = textBox({
		Size = UDim2.new(1, 0, 0, 42),
		PlaceholderText = STR.emoteNamePlaceholder,
		LayoutOrder = 3,
		Parent = formScroll,
	})
	label({
		Text = "Asset ID",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.SubText,
		Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = 4,
		Parent = formScroll,
	})
	local idBox = textBox({
		Size = UDim2.new(1, 0, 0, 74),
		AutomaticSize = Enum.AutomaticSize.Y,
		MultiLine = true,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		PlaceholderText = STR.emoteIdPlaceholder,
		LayoutOrder = 5,
		Parent = formScroll,
	})
	label({
		Text = STR.emoteIdHint,
		TextSize = 12,
		TextColor3 = C.SubText,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 6,
		Parent = formScroll,
	})

	local loopToggle
	loopToggle = toggleRow(formScroll, STR.emoteLoop, 7, function(v)
		formLoop = v
		loopToggle.Set(v)
	end)

	local speedRow = create("Frame", {
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.3,
		LayoutOrder = 8,
		Parent = formScroll,
	})
	corner(speedRow, R(14))
	label({
		Text = "Speed",
		TextSize = 13,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -100, 1, 0),
		Parent = speedRow,
	})
	local speedBtn = create("TextButton", {
		Text = "1x",
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = C.Text,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(70, 30),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.88,
		Parent = speedRow,
	})
	corner(speedBtn, R(15))
	makePressable(speedBtn, speedBtn, 0.92)
	local function setSpeedIdx(i)
		formSpeedIdx = i
		speedBtn.Text = string.format("%gx", SPEEDS[i])
	end
	speedBtn.Activated:Connect(function()
		setSpeedIdx(formSpeedIdx % #SPEEDS + 1)
	end)

	local formError = label({
		TextSize = 13,
		TextColor3 = C.Danger,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
		LayoutOrder = 9,
		Parent = formScroll,
	})
	local formBtnRow = create("Frame", {
		Size = UDim2.new(1, 0, 0, 46),
		BackgroundTransparency = 1,
		LayoutOrder = 10,
		Parent = formScroll,
	})
	local formCancel = ghostButton(formBtnRow, "Cancel", { Size = UDim2.new(0.36, -5, 1, 0), Text = "Cancel" })
	local formSubmit, formSubmitText = primaryButton(formBtnRow, "Add", {
		Position = UDim2.new(0.36, 5, 0, 0),
		Size = UDim2.new(0.64, -5, 1, 0),
	})

	local function setFormError(msg)
		if msg then
			formError.Text = msg
			formError.Visible = true
			shake(formSubmit)
		else
			formError.Visible = false
		end
	end

	closeForm = function()
		nameBox:ReleaseFocus()
		idBox:ReleaseFocus()
		formWrap.Visible = false
	end

	openForm = function(mode, editId)
		formMode = mode
		formEditId = editId
		formError.Visible = false
		if mode == "edit" then
			local e = Store.GetEmote(editId)
			if not e then
				return
			end
			formTitle.Text = STR.emoteEditTitle
			nameBox.Text = e.Name
			idBox.Text = string.format("%.0f", e.AssetId)
			formLoop = e.Loop and true or false
			local idx = table.find(SPEEDS, e.Speed) or 3
			setSpeedIdx(idx)
			formSubmitText.Text = "Save"
		else
			formTitle.Text = STR.emoteAddTitle
			nameBox.Text = ""
			idBox.Text = ""
			formLoop = false
			setSpeedIdx(3)
			formSubmitText.Text = "Add"
		end
		loopToggle.Set(formLoop)
		formScroll.CanvasPosition = Vector2.new(0, 0)
		formScale.Scale = 0.94
		formWrap.Visible = true
		tween(formScale, TI_BACK, { Scale = 1 })
	end

	local function submitForm()
		local ids, bad = Importer.ParseIdList(idBox.Text)
		if not ids then
			setFormError(string.format(STR.errEmoteBadId, bad))
			return
		end
		if #ids == 0 then
			setFormError(STR.errEmoteNoId)
			return
		end
		local nameText = Importer.SanitizeName(nameBox.Text)
		local speed = SPEEDS[formSpeedIdx]

		if formMode == "edit" then
			local e = Store.GetEmote(formEditId)
			if not e then
				closeForm()
				return
			end
			if #ids ~= 1 then
				setFormError(STR.errEmoteEditSingle)
				return
			end
			local finalName = e.Name
			if nameText ~= "" then
				finalName = nameText
			end
			Store.UpdateEmote(e.Id, finalName, ids[1], formLoop, speed)
			showToast(STR.emoteSaved, C.Success)
			closeForm()
			return
		end

		local current = #Store.GetEmotes()
		local room = MAX_EMOTES - current
		if room <= 0 then
			setFormError(string.format(STR.emoteLimit, MAX_EMOTES))
			return
		end
		local list = {}
		for i, id in ipairs(ids) do
			if i > room then
				break
			end
			local name = "Emote " .. (current + i)
			if #ids == 1 and nameText ~= "" then
				name = nameText
			end
			table.insert(list, { Name = name, AssetId = id, Loop = formLoop, Speed = speed })
		end
		page = math.ceil((current + 1) / PER_PAGE) -- ไปหน้าที่อีโมตใหม่อยู่
		Store.AddEmotes(list)
		showToast(string.format(STR.emoteAdded, #list), C.Success)
		closeForm()
	end

	formClose.Activated:Connect(function()
		closeForm()
	end)
	formCancel.Activated:Connect(function()
		closeForm()
	end)
	formSubmit.Activated:Connect(submitForm)
	idBox:GetPropertyChangedSignal("Text"):Connect(function()
		if formError.Visible then
			formError.Visible = false
		end
	end)

	------------------------------------------------------------------
	-- จัดขนาด/ตำแหน่ง (ปรับตามหน้าจอ) และอัปเดตเนื้อหา
	------------------------------------------------------------------
	local function layout()
		local v = gui.AbsoluteSize
		local W = math.clamp(math.min(v.X - 24, v.Y - 132), 150, 330)
		local r = W * 0.36
		local d = W * 0.24
		local hubSize = W * 0.3
		bubbleTextSize = math.clamp(math.floor(W * 0.042), 9, 13)

		group.Size = UDim2.fromOffset(math.max(W, 290), W + 112)
		disc.Size = UDim2.fromOffset(W, W)
		ring.Size = UDim2.fromOffset(r * 2, r * 2)
		for i, b in ipairs(bubbles) do
			local a = math.rad((i - 1) * 45)
			b.btn.Size = UDim2.fromOffset(d, d)
			b.btn.Position = UDim2.fromOffset(W / 2 + r * math.sin(a), W / 2 - r * math.cos(a))
		end
		hub.Size = UDim2.fromOffset(hubSize, hubSize)
		navBar.Position = UDim2.new(0.5, 0, 0, W + 12)
		actionBar.Position = UDim2.new(0.5, 0, 0, W + 12 + 46 + 8)
		form.Size = UDim2.fromOffset(math.clamp(v.X - 24, 260, 360), math.clamp(v.Y - 28, 240, 420))
	end

	refresh = function(animate)
		local emotes = Store.GetEmotes()
		local n = pageCount()
		if page > n then
			page = n
		end
		if page < 1 then
			page = 1
		end
		pageLabel.Text = page .. " / " .. n

		if selectedId and not Store.GetEmote(selectedId) then
			selectedId = nil
		end

		for i, b in ipairs(bubbles) do
			local e = emotes[(page - 1) * PER_PAGE + i]
			local bg = C.Panel
			local bgAlpha = 0.65
			local strokeColor = C.White
			local strokeAlpha = 0.94
			local thickness = 1.5

			if e then
				b.name.Text = e.Name
				b.name.TextSize = bubbleTextSize
				b.name.TextColor3 = C.Text
				b.num.Visible = true
				bgAlpha = 0.15
				strokeAlpha = 0.88
				if e.Thumb then
					b.img.Image = e.Thumb
					b.img.Visible = true
					b.name.Position = UDim2.fromScale(0.5, 0.8)
					b.name.Size = UDim2.fromScale(0.9, 0.34)
					b.name.TextStrokeTransparency = 0.3
				else
					b.img.Visible = false
					b.name.Position = UDim2.fromScale(0.5, 0.56)
					b.name.Size = UDim2.fromScale(0.86, 0.5)
					b.name.TextStrokeTransparency = 1
				end
				if e.Id == playingId then
					bg = C.Accent
					bgAlpha = 0.05
					strokeColor = C.Accent
					strokeAlpha = 0
					thickness = 3
				end
				if arrange and e.Id == selectedId then
					strokeColor = C.White
					strokeAlpha = 0
					thickness = 3
				end
			else
				b.img.Visible = false
				b.name.Position = UDim2.fromScale(0.5, 0.56)
				b.name.Size = UDim2.fromScale(0.86, 0.5)
				b.name.TextStrokeTransparency = 1
				b.name.Text = "+"
				b.name.TextSize = 22
				b.name.TextColor3 = C.SubText
				b.num.Visible = false
			end

			tween(b.btn, TI_FAST, { BackgroundColor3 = bg, BackgroundTransparency = bgAlpha })
			tween(b.stroke, TI_FAST, { Color = strokeColor, Transparency = strokeAlpha, Thickness = thickness })

			if animate then
				-- เปลี่ยนหน้า: ข้อความค่อยๆ โผล่ไล่ทีละช่อง
				b.name.TextTransparency = 1
				task.delay((i - 1) * 0.025, function()
					tween(b.name, TI_FAST, { TextTransparency = 0 })
				end)
			end
		end

		local hasSelection = arrange and selectedId ~= nil
		actionBar.Visible = arrange
		hintLabel.Visible = arrange and not hasSelection
		actionChips.Visible = hasSelection
		if not hasSelection and delArmed then
			delArmed = false
			delBtn.Text = "×"
		end

		local arrangeBg = C.White
		local arrangeAlpha = 0.92
		if arrange then
			arrangeBg = C.Accent
			arrangeAlpha = 0
		end
		tween(arrangeBtn, TI_FAST, { BackgroundColor3 = arrangeBg, BackgroundTransparency = arrangeAlpha })
		if playingId then
			stopBtn.TextTransparency = 0
		else
			stopBtn.TextTransparency = 0.6
		end
	end

	local function setPage(p, animate)
		local n = pageCount()
		page = ((p - 1) % n) + 1
		refresh(animate)
	end

	function ctl.RefreshButton()
		if playingId then
			emoteStroke.Color = C.Accent
			tween(emoteStroke, TI_FAST, { Transparency = 0.05 })
		else
			emoteStroke.Color = C.White
			tween(emoteStroke, TI_FAST, { Transparency = 0.82 })
		end
	end

	------------------------------------------------------------------
	-- เปิด/ปิดวงล้อ
	------------------------------------------------------------------
	function ctl.IsOpen()
		return isOpen
	end

	function ctl.Open()
		if isOpen then
			return
		end
		isOpen = true
		if ctx.onOpen then
			ctx.onOpen()
		end
		layout()
		overlay.Visible = true
		group.GroupTransparency = 1
		groupScale.Scale = 0.85
		tween(group, TI_MED, { GroupTransparency = 0 })
		tween(groupScale, TI_BACK, { Scale = 1 })
		tween(backdrop, TI_MED, { BackgroundTransparency = 0.55 })
		refresh(true)
	end

	function ctl.Close()
		if not isOpen then
			return
		end
		isOpen = false
		closeForm()
		arrange = false
		selectedId = nil
		tween(group, TI_FAST, { GroupTransparency = 1 })
		tween(groupScale, TI_FAST, { Scale = 0.92 })
		tween(backdrop, TI_FAST, { BackgroundTransparency = 1 })
		task.delay(0.2, function()
			if not isOpen then
				overlay.Visible = false
			end
		end)
	end

	function ctl.Toggle()
		if isOpen then
			ctl.Close()
		else
			ctl.Open()
		end
	end

	------------------------------------------------------------------
	-- การกดต่างๆ
	------------------------------------------------------------------
	local function onSlot(i)
		local emotes = Store.GetEmotes()
		local e = emotes[(page - 1) * PER_PAGE + i]
		if not e then
			if not arrange then
				openForm("add", nil)
			end
			return
		end
		if arrange then
			if selectedId == e.Id then
				selectedId = nil
				refresh(false)
			elseif selectedId then
				Store.SwapEmotes(selectedId, e.Id) -- แตะช่องอื่น = สลับตำแหน่ง
			else
				selectedId = e.Id
				refresh(false)
			end
			return
		end
		local wasPlaying = (playingId == e.Id)
		local ok = EmoteSystem.Play(e)
		if ok and not wasPlaying and Store.GetSettings().CloseWheelOnPlay then
			ctl.Close()
		end
	end

	for i, b in ipairs(bubbles) do
		b.btn.Activated:Connect(function()
			onSlot(i)
		end)
	end

	local function moveSelected(newIndex)
		local idx = selectedId and Store.GetEmoteIndex(selectedId)
		if not idx then
			return
		end
		newIndex = math.clamp(newIndex, 1, #Store.GetEmotes())
		if newIndex == idx then
			return
		end
		page = math.ceil(newIndex / PER_PAGE) -- ตามอีโมตไปหน้าใหม่
		Store.MoveEmote(selectedId, newIndex)
	end

	earlierBtn.Activated:Connect(function()
		local idx = selectedId and Store.GetEmoteIndex(selectedId)
		if idx then
			moveSelected(idx - 1)
		end
	end)
	laterBtn.Activated:Connect(function()
		local idx = selectedId and Store.GetEmoteIndex(selectedId)
		if idx then
			moveSelected(idx + 1)
		end
	end)
	topBtn.Activated:Connect(function()
		moveSelected(1)
	end)
	editBtn.Activated:Connect(function()
		if selectedId then
			openForm("edit", selectedId)
		end
	end)
	delBtn.Activated:Connect(function()
		if not selectedId then
			return
		end
		if delArmed then
			local e = Store.GetEmote(selectedId)
			local name = "Emote"
			if e then
				name = e.Name
			end
			if playingId == selectedId then
				EmoteSystem.Stop()
			end
			delArmed = false
			delBtn.Text = "×"
			Store.RemoveEmote(selectedId)
			showToast(string.format(STR.emoteDeleted, name), C.Danger)
			return
		end
		delArmed = true
		delBtn.Text = "?"
		showToast(STR.deleteConfirm, C.Danger)
		task.delay(2.5, function()
			if delArmed then
				delArmed = false
				delBtn.Text = "×"
			end
		end)
	end)

	prevBtn.Activated:Connect(function()
		setPage(page - 1, true)
	end)
	nextBtn.Activated:Connect(function()
		setPage(page + 1, true)
	end)
	arrangeBtn.Activated:Connect(function()
		arrange = not arrange
		selectedId = nil
		refresh(false)
	end)
	stopBtn.Activated:Connect(function()
		EmoteSystem.Stop()
	end)
	hub.Activated:Connect(function()
		openForm("add", nil)
	end)
	backdrop.Activated:Connect(function()
		ctl.Close()
	end)
	emoteBtn.Activated:Connect(function()
		if ctx.isEditing() then
			return
		end
		ctl.Toggle()
	end)

	-- คีย์ลัดบน PC: เลข 1-8 เล่นช่องนั้น, ลูกศรซ้าย/ขวาเปลี่ยนหน้า
	local keyMap = {
		[Enum.KeyCode.One] = 1,
		[Enum.KeyCode.Two] = 2,
		[Enum.KeyCode.Three] = 3,
		[Enum.KeyCode.Four] = 4,
		[Enum.KeyCode.Five] = 5,
		[Enum.KeyCode.Six] = 6,
		[Enum.KeyCode.Seven] = 7,
		[Enum.KeyCode.Eight] = 8,
	}
	Janitor.Add(UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not isOpen or formWrap.Visible or (ctx.isBrowserOpen and ctx.isBrowserOpen()) then
			return
		end
		local n = keyMap[input.KeyCode]
		if n then
			onSlot(n)
		elseif input.KeyCode == Enum.KeyCode.Left then
			setPage(page - 1, true)
		elseif input.KeyCode == Enum.KeyCode.Right then
			setPage(page + 1, true)
		end
	end))

	Store.Changed:Connect(function()
		refresh(false)
	end)
	EmoteSystem.State:Connect(function(id)
		playingId = id
		refresh(false)
		ctl.RefreshButton()
	end)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)

	layout()
	refresh(false)
	return ctl
end


--------------------------------------------------------------------
-- หน้าค้นหา: อีโมต (mode = "emote") หรือชุดท่า Animation Pack (mode = "bundle")
-- ผลลัพธ์เป็นการ์ดมีรูปตัวอย่าง กด Add เพื่อเพิ่มเข้าวงล้อ / คลัง (ชุดท่าผูก Slot 1/2 ได้เลย)
--------------------------------------------------------------------
function UI.BuildBrowser(ctx)
	local gui = ctx.gui
	local showToast = ctx.toast
	local ctl = {}

	local isOpen = false
	local mode = "emote"
	local token = 0
	local nextCursor = nil
	local lastQuery = ""
	local cardCount = 0
	local cellW = 150
	local busy = {}
	local added = {}

	local overlay = create("Frame", {
		Name = "BrowserOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 40,
		Parent = gui,
	})
	local dim = create("TextButton", {
		Text = "",
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Black,
		BackgroundTransparency = 1,
		Parent = overlay,
	})
	local panel = create("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(380, 520),
		BackgroundColor3 = C.White,
		BackgroundTransparency = 0.04,
		Parent = overlay,
	})
	corner(panel, R(20))
	gradient(panel, C.WindowTop, C.Window, 90)
	stroke(panel, C.White, 0.7, 1.2)
	local panelScale = create("UIScale", { Parent = panel })

	-- หัวข้อ + ปุ่มปิด
	local title = label({
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.new(1, -70, 0, 54),
		Parent = panel,
	})
	local closeChip = chip(panel, "×", 1, 32)
	closeChip.TextSize = 18
	closeChip.Size = UDim2.fromOffset(32, 32)
	closeChip.AnchorPoint = Vector2.new(1, 0)
	closeChip.Position = UDim2.new(1, -14, 0, 11)

	-- ช่องค้นหา + ปุ่ม Search
	local searchRow = create("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 56),
		Size = UDim2.new(1, -28, 0, 42),
		Parent = panel,
	})
	local searchBox = textBox({
		Size = UDim2.new(1, -86, 1, 0),
		PlaceholderText = STR.browsePlaceholder,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = searchRow,
	})
	local searchBtn = primaryButton(searchRow, "Search", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(78, 42),
	})

	local statusLabel = label({
		TextSize = 12,
		TextColor3 = C.SubText,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(16, 104),
		Size = UDim2.new(1, -32, 0, 18),
		Parent = panel,
	})

	-- รายการผลลัพธ์ (กริด 2 คอลัมน์ + ปุ่ม Load more)
	local results = scroller("Results", panel)
	results.Position = UDim2.fromOffset(0, 128)
	results.Size = UDim2.new(1, 0, 1, -128)
	padding(results, 4, 14, 14, 14)
	create("UIListLayout", { Padding = R(10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = results })

	local gridHolder = create("Frame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1,
		Parent = results,
	})
	local grid = create("UIGridLayout", {
		CellSize = UDim2.fromOffset(150, 222),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		Parent = gridHolder,
	})
	local moreBtn = ghostButton(results, "Load more", {
		Size = UDim2.new(1, 0, 0, 42),
		LayoutOrder = 2,
		Visible = false,
	})

	local function setStatus(text, isError)
		statusLabel.Text = text
		if isError then
			statusLabel.TextColor3 = C.Danger
		else
			statusLabel.TextColor3 = C.SubText
		end
	end

	local function relayout()
		local v = gui.AbsoluteSize
		local W = math.clamp(v.X - 24, 280, 420)
		local H = math.clamp(v.Y - 24, 300, 560)
		panel.Size = UDim2.fromOffset(W, H)
		cellW = math.floor((W - 28 - 8) / 2)
		grid.CellSize = UDim2.fromOffset(cellW, cellW + 72)
	end

	local function clearResults()
		for _, child in ipairs(gridHolder:GetChildren()) do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		cardCount = 0
		moreBtn.Visible = false
	end

	-- เพิ่มอีโมตเข้าวงล้อ (แปลง ID ร้านค้าเป็น Animation ID ก่อนถ้าทำได้)
	local function addEmote(item, btn)
		local key = "emote:" .. Catalog.IdStr(item.id)
		if busy[key] or added[key] then
			return
		end
		if #Store.GetEmotes() >= CONFIG.MaxEmotes then
			showToast(string.format(STR.emoteLimit, CONFIG.MaxEmotes), C.Danger)
			return
		end
		busy[key] = true
		btn.Text = "..."
		task.spawn(function()
			local animId = Catalog.ResolveEmote(item.id)
			local name = Importer.SanitizeName(item.name)
			if name == "" then
				name = "Emote"
			end
			Store.AddEmotes({
				{
					Name = name,
					AssetId = animId or item.id,
					Loop = false,
					Speed = 1,
					Thumb = item.thumb,
					Catalog = (animId == nil),
				},
			})
			busy[key] = nil
			added[key] = true
			btn.Text = "Added"
			tween(btn, TI_FAST, { BackgroundColor3 = C.White, BackgroundTransparency = 0.88 })
			if animId then
				showToast(string.format(STR.browseAdded, name), C.Success)
			else
				showToast(string.format(STR.browseAddedUnresolved, name), C.Success)
			end
		end)
	end

	-- เพิ่มชุดท่าเข้าคลัง (slot = 1/2 ผูก Slot ให้เลย)
	local function addPack(item, btn, slot)
		local key = "bundle:" .. Catalog.IdStr(item.id)
		if busy[key] then
			return
		end
		busy[key] = true
		local oldText = btn.Text
		btn.Text = "..."
		task.spawn(function()
			local data, err = Catalog.GetBundleData(item)
			busy[key] = nil
			btn.Text = oldText
			if not data then
				showToast(err, C.Danger)
				return
			end
			local name = Importer.SanitizeName(item.name)
			if name == "" then
				name = "Pack"
			end
			local set = Store.AddSet(name, data)
			if slot then
				Store.AssignSlot(slot, set.Id)
				showToast(string.format(STR.browsePackAssigned, set.Name, slot), slotColor(slot))
			else
				showToast(string.format(STR.browsePackAdded, set.Name), C.Success)
			end
		end)
	end

	local function buildCard(item)
		cardCount = cardCount + 1
		local card = create("Frame", {
			Name = "Card",
			BackgroundColor3 = C.Panel,
			BackgroundTransparency = 0.25,
			LayoutOrder = cardCount,
			Parent = gridHolder,
		})
		corner(card, R(14))
		stroke(card, C.White, 0.92, 1)

		local img = create("ImageLabel", {
			BackgroundColor3 = C.Window,
			BackgroundTransparency = 0.3,
			Image = item.thumb,
			ScaleType = Enum.ScaleType.Crop,
			Position = UDim2.fromOffset(6, 6),
			Size = UDim2.new(1, -12, 1, -84),
			Parent = card,
		})
		corner(img, R(10))
		label({
			Text = item.name,
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.new(0, 8, 1, -74),
			Size = UDim2.new(1, -16, 0, 32),
			Parent = card,
		})

		local row = create("Frame", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 8, 1, -36),
			Size = UDim2.new(1, -16, 0, 30),
			Parent = card,
		})
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = R(6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = row,
		})

		if item.kind == "emote" then
			local key = "emote:" .. Catalog.IdStr(item.id)
			local addBtn = chip(row, "Add", 1, cellW - 16)
			if added[key] then
				addBtn.Text = "Added"
			else
				addBtn.BackgroundColor3 = C.Accent
				addBtn.BackgroundTransparency = 0
			end
			addBtn.Activated:Connect(function()
				addEmote(item, addBtn)
			end)
		else
			local addBtn = chip(row, "Add", 1, cellW - 16 - 72)
			addBtn.BackgroundColor3 = C.Accent
			addBtn.BackgroundTransparency = 0
			addBtn.Activated:Connect(function()
				addPack(item, addBtn, nil)
			end)
			for slot = 1, 2 do
				local sb = chip(row, tostring(slot), slot + 1, 30)
				sb.BackgroundColor3 = slotColor(slot)
				sb.BackgroundTransparency = 0
				sb.Activated:Connect(function()
					addPack(item, addBtn, slot)
				end)
			end
		end
	end

	local function doSearch(loadMore)
		if not Catalog.Available() then
			clearResults()
			setStatus(STR.browseNoHttp, true)
			return
		end
		token = token + 1
		local my = token
		if not loadMore then
			lastQuery = Importer.SanitizeName(searchBox.Text)
			nextCursor = nil
			clearResults()
		end
		moreBtn.Visible = false
		setStatus(STR.browseLoading, false)

		task.spawn(function()
			local cursor = nil
			if loadMore then
				cursor = nextCursor
			end
			local items, newCursor, err = Catalog.Search(mode, lastQuery, cursor)
			if my ~= token or not isOpen then
				return
			end
			if not items then
				setStatus(err, true)
				return
			end
			for _, item in ipairs(items) do
				buildCard(item)
			end
			nextCursor = newCursor
			moreBtn.Visible = (newCursor ~= nil and cardCount > 0)
			if cardCount == 0 then
				setStatus(STR.browseNoResults, false)
			else
				setStatus(string.format(STR.browseCount, cardCount), false)
			end
		end)
	end

	function ctl.IsOpen()
		return isOpen
	end

	function ctl.Close()
		if not isOpen then
			return
		end
		isOpen = false
		token = token + 1 -- ยกเลิกการค้นหาที่ค้างอยู่
		searchBox:ReleaseFocus()
		tween(panelScale, TI_FAST, { Scale = 0.94 })
		tween(dim, TI_FAST, { BackgroundTransparency = 1 })
		task.delay(0.18, function()
			if not isOpen then
				overlay.Visible = false
			end
		end)
	end

	function ctl.Open(newMode)
		mode = newMode or "emote"
		isOpen = true
		relayout()
		if mode == "emote" then
			title.Text = STR.browseEmoteTitle
		else
			title.Text = STR.browsePackTitle
		end
		searchBox.Text = ""
		overlay.Visible = true
		panelScale.Scale = 0.94
		tween(panelScale, TI_BACK, { Scale = 1 })
		tween(dim, TI_MED, { BackgroundTransparency = 0.45 })
		doSearch(false)
	end

	closeChip.Activated:Connect(function()
		ctl.Close()
	end)
	dim.Activated:Connect(function()
		ctl.Close()
	end)
	searchBtn.Activated:Connect(function()
		doSearch(false)
	end)
	searchBox.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			doSearch(false)
		end
	end)
	moreBtn.Activated:Connect(function()
		doSearch(true)
	end)

	return ctl
end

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
	-- ปุ่มลอย 3 ปุ่ม (มุมซ้ายบน ใต้โลโก้ Roblox) ย้ายตำแหน่งได้จากเมนู Arrange buttons
	------------------------------------------------------------------
	local layoutCtl = nil -- โหมดจัดตำแหน่งปุ่ม (สร้างทีหลัง)
	local emoteCtl = nil -- วงล้ออีโมต (สร้างทีหลัง)
	local browserCtl = nil -- หน้าค้นหา (สร้างทีหลัง)
	local floating = {} -- ปุ่มลอยทั้งหมด ใช้ตอนจัดตำแหน่ง

	local function roundButton(name, key, index)
		local btn = create("TextButton", {
			Name = name,
			Text = "",
			AutoButtonColor = false,
			Position = defaultButtonPosition(index),
			Size = UDim2.fromOffset(S, S),
			BackgroundColor3 = Color3.fromRGB(22, 24, 30),
			BackgroundTransparency = 0.2,
			ZIndex = 30,
			Parent = gui,
		})
		corner(btn, CIRCLE)
		local st = stroke(btn, C.White, 0.82, 1.2)
		makePressable(btn, btn, 0.88)
		table.insert(floating, { name = key, btn = btn, stroke = st, index = index })
		return btn, st
	end

	-- ปุ่ม 1: Animation Menu (ไอคอนแท่งสามแท่งแบบ equalizer วาดด้วย Frame)
	local menuBtn, menuStroke = roundButton("AnimationMenu", "menu", 1)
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
	local quickBtn, quickStroke = roundButton("QuickSwitch", "quick", 2)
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
		if layoutCtl and layoutCtl.IsEditing() then
			return
		end
		local ok, target = Store.ToggleSlot()
		if ok then
			pulse(slotColor(target))
			showToast(string.format(STR.toastSwitched, target, Store.GetSlotSet(target).Name), slotColor(target))
		else
			shake(quickBtn)
			showToast(string.format(STR.toastSlotEmpty, target), C.Danger)
		end
	end)

	-- ปุ่ม 3: Emote Wheel (ไอคอนวงแหวน + จุดกลาง)
	local emoteBtn, emoteStroke = roundButton("EmoteWheel", "emote", 3)
	local ringIcon = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		Parent = emoteBtn,
	})
	corner(ringIcon, CIRCLE)
	stroke(ringIcon, C.White, 0, 2)
	local ringDot = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = C.White,
		Parent = emoteBtn,
	})
	corner(ringDot, CIRCLE)

	------------------------------------------------------------------
	-- Animation Manager (หน้าต่างหลัก)  Root > Shadow + Window(CanvasGroup)
	------------------------------------------------------------------
	local root = create("Frame", {
		Name = "ManagerRoot",
		ZIndex = 10,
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
	gradient(badge, C.Accent, C.AccentDeep, 45)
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

	local mainView = scroller("Main", body)
	padding(mainView, 14, 14, 16, 14)
	create("UIListLayout", { Padding = R(10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = mainView })

	local editorView = scroller("Editor", body)
	editorView.Position = UDim2.fromScale(1, 0)
	editorView.Visible = false
	padding(editorView, 14, 14, 16, 14)
	create("UIListLayout", { Padding = R(10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = editorView })

	------------------------------------------------------------------
	-- Editor view: ใช้ร่วมกันทั้ง Import (วาง JSON) และ Edit (แก้ชุดเดิม)
	------------------------------------------------------------------
	local editor = { mode = "import", setId = nil, assign = { false, false } }
	local currentView = "main"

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

	-- ค้นหาชุดท่า (Animation Pack) จากแคตตาล็อก Roblox
	local browsePackBtn = ghostButton(mainView, "Search animation packs", { LayoutOrder = 6 })
	browsePackBtn.Activated:Connect(function()
		if browserCtl then
			browserCtl.Open("bundle")
		end
	end)

	-- ตั้งค่า: จัดตำแหน่งปุ่มลอย + พฤติกรรมอีโมต
	sectionLabel("Settings", 7)
	local arrangeFloatBtn = ghostButton(mainView, "Arrange floating buttons", { LayoutOrder = 8 })
	arrangeFloatBtn.Activated:Connect(function()
		if layoutCtl then
			layoutCtl.Start()
		end
	end)
	local stopMoveToggle = toggleRow(mainView, STR.settingsStopMove, 9, function(v)
		Store.SetSetting("StopEmoteOnMove", v)
	end)
	local closeWheelToggle = toggleRow(mainView, STR.settingsCloseWheel, 10, function(v)
		Store.SetSetting("CloseWheelOnPlay", v)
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
		local st = Store.GetSettings()
		stopMoveToggle.Set(st.StopEmoteOnMove)
		closeWheelToggle.Set(st.CloseWheelOnPlay)
		if layoutCtl and not layoutCtl.IsEditing() then
			layoutCtl.Apply(false)
		end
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

	-- คืนสไตล์ขอบปุ่มลอยหลังออกจากโหมดจัดตำแหน่ง
	local function restoreStrokes()
		for _, f in ipairs(floating) do
			tween(f.stroke, TI_FAST, { Thickness = 1.2, Color = C.White, Transparency = 0.82 })
		end
		if isOpen then
			tween(menuStroke, TI_FAST, { Transparency = 0.3 })
		end
		refreshQuick()
		if emoteCtl then
			emoteCtl.RefreshButton()
		end
	end

	layoutCtl = UI.BuildLayoutEditor({
		gui = gui,
		floating = floating,
		toast = showToast,
		closeAll = function()
			setOpen(false)
			if emoteCtl then
				emoteCtl.Close()
			end
			if browserCtl then
				browserCtl.Close()
			end
		end,
		restoreStrokes = restoreStrokes,
	})
	browserCtl = UI.BuildBrowser({ gui = gui, toast = showToast })
	emoteCtl = UI.BuildEmotes({
		gui = gui,
		openBrowser = function(mode)
			browserCtl.Open(mode)
		end,
		isBrowserOpen = function()
			return browserCtl.IsOpen()
		end,
		toast = showToast,
		emoteBtn = emoteBtn,
		emoteStroke = emoteStroke,
		isEditing = layoutCtl.IsEditing,
		onOpen = function()
			setOpen(false)
		end,
	})
	layoutCtl.Apply(false)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if not layoutCtl.IsEditing() then
			layoutCtl.Apply(false)
		end
	end)

	menuBtn.Activated:Connect(function()
		if layoutCtl.IsEditing() then
			return
		end
		emoteCtl.Close()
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
-- เก็บ: ชุด Animation, Slot 1/2, อีโมต, ตั้งค่า และตำแหน่งปุ่มลอย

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

	-- คืนค่า (จำนวนชุด Animation, จำนวนอีโมต) ที่โหลดได้
	function Persistence.Load()
		if not Persistence.Available() then
			return 0, 0
		end
		local ok, decoded = pcall(function()
			if not isfile(FILE_NAME) then
				return nil
			end
			return HttpService:JSONDecode(readfile(FILE_NAME))
		end)
		if not ok or type(decoded) ~= "table" then
			return 0, 0
		end

		-- ชุด Animation: ตรวจทีละชุด ชุดไหนเสียให้ข้าม ไม่ทำให้ชุดอื่นหายไปด้วย
		local parsedList, mapping = {}, {}
		if type(decoded.Sets) == "table" then
			for i, obj in ipairs(decoded.Sets) do
				if type(obj) == "table" then
					local parsed = Importer.ParseValue(obj)
					if parsed and parsed[1] then
						table.insert(parsedList, parsed[1])
						mapping[i] = #parsedList
					end
				end
			end
		end
		if #parsedList > 0 then
			local slotIndexes = {}
			if type(decoded.Slots) == "table" then
				for slot = 1, 2 do
					slotIndexes[slot] = mapping[decoded.Slots[slot]]
				end
			end
			Store.Restore(parsedList, slotIndexes, decoded.Active)
		end

		-- อีโมต
		local emoteList = {}
		if type(decoded.Emotes) == "table" then
			for _, e in ipairs(decoded.Emotes) do
				if type(e) == "table" then
					local id = Importer.ExtractAssetId(e.AssetId)
					if id then
						local name = Importer.SanitizeName(e.Name or "")
						if name == "" then
							name = "Emote"
						end
						local speed = 1
						if type(e.Speed) == "number" then
							speed = math.clamp(e.Speed, 0.25, 3)
						end
						local thumb = nil
						if type(e.Thumb) == "string" and e.Thumb:sub(1, 11) == "rbxthumb://" then
							thumb = e.Thumb
						end
						table.insert(emoteList, {
							Name = name,
							AssetId = id,
							Loop = (e.Loop == true),
							Speed = speed,
							Thumb = thumb,
							Catalog = (e.Catalog == true),
						})
					end
				end
			end
		end
		if #emoteList > 0 then
			Store.RestoreEmotes(emoteList)
		end

		Store.RestoreSettings(decoded.Settings)
		return #parsedList, #emoteList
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

-- แจ้งเตือนจากระบบ Animation / อีโมต ผ่าน Toast
AnimationSystem.Status:Connect(function(_, message)
	ui.Toast(message, C.Danger)
end)
EmoteSystem.Status:Connect(function(message)
	ui.Toast(message, C.Danger)
end)

-- เมื่อชุดที่ใช้งานเปลี่ยน (สลับ Slot / ผูกชุด / แก้ไข / ลบ) ให้ตัวละครเปลี่ยน Animation ตามทันที
Store.Changed:Connect(function()
	AnimationSystem.SetActiveSet(Store.GetActiveSet())
end)

local restoredSets, restoredEmotes = Persistence.Load()
Persistence.Init()
AnimationSystem.Init()
EmoteSystem.Init()
if restoredSets > 0 or restoredEmotes > 0 then
	ui.Toast(string.format(STR.restored, restoredSets, restoredEmotes), C.Success)
end

-- รอบถัดไปที่รันสคริปต์ซ้ำ จะเรียกฟังก์ชันนี้เพื่อหยุดอีโมต คืนท่าเดิม และลบ UI เก่า
ENV.__AnimSwitcherCleanup = function()
	EmoteSystem.Stop()
	AnimationSystem.Shutdown()
	Janitor.Clean()
end
