--[[
	ClarovUi - sidebar + two-column UI library for Roblox (Luau)
	Layout:   Window -> Sidebar (tabs) -> Page (two columns) -> Card -> widgets
	Widgets:  AddToggle, AddCheck, AddSlider, AddRange, AddDropdown, AddMulti, AddBindRow, AddColorRow,
	          AddButtons, AddInput, AddConfigList, AddLabel, AddTitle, AddAccentPresets
	Every value widget has a unique flag; the value lives in Library.Flags[flag].
	Options on every widget:  Depends = "flag" | {"flag", ...}  (dimmed + inactive until all are true)
	                          PanicValue = <value>              (applied by the panic key)
	                          Config = false                    (exclude from saved configs)
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")

local genv = (typeof(getgenv) == "function" and getgenv()) or _G
if genv.__MenuLib and genv.__MenuLib.Alive then
	pcall(function() genv.__MenuLib:Unload() end)
end

---------------------------------------------------------------------------------------------------
-- CONFIG: everything environment-specific lives here
---------------------------------------------------------------------------------------------------
local CONFIG = {
	Title = "clarov's ui",
	Folder = "ClarovUI",                 -- executor workspace folder; configs go to <Folder>/configs
	WindowSize = Vector2.new(940, 620),
	SidebarWidth = 176,
	FontFamily = "rbxasset://fonts/families/GothamSSm.json",
	Zoom = { 0.8, 0.9, 1, 1.1, 1.25, 1.5 },
	ToastSeconds = 4,
}

local IS_MOBILE = UIS.TouchEnabled and not UIS.KeyboardEnabled
if IS_MOBILE then
	CONFIG.WindowSize = Vector2.new(620, 380)
	CONFIG.SidebarWidth = 148
end

local Icons = {}

---------------------------------------------------------------------------------------------------
-- Theme
---------------------------------------------------------------------------------------------------
local function C(r, g, b) return Color3.fromRGB(r, g, b) end
local ink = {
	card = C(18, 20, 24), raised = C(29, 30, 34), edge = C(38, 40, 44), cardEdge = C(36, 38, 42),
	bright = C(243, 245, 249), label = C(174, 175, 179), muted = C(119, 120, 124), faint = C(80, 81, 85),
	dark = C(24, 25, 29), danger = C(244, 134, 142), knob = C(37, 38, 42), hover = C(40, 42, 47),
	window = C(14, 15, 18), sidebar = C(16, 17, 20), grey = C(111, 112, 117), white = C(255, 255, 255),
}

---------------------------------------------------------------------------------------------------
-- Library state
---------------------------------------------------------------------------------------------------
local Library = {
	Flags = {}, Elements = {}, ElementOrder = {}, Dependents = {}, Connections = {},
	AccentBinders = {}, KeybindRows = {}, UnloadCallbacks = {}, PanicCallbacks = {},
	Accent = ink.bright, Animations = true, Binding = false, MenuVisible = true,
	Scale = 1, Zoom = 1, Fit = 1, ActiveConfig = "default", SelectedConfig = nil,
	Alive = true, Loaded = false, Minimized = false, _minGen = 0, _toastGen = 0, _builtin = {},
}

local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Library.Connections, c)
	return c
end

---------------------------------------------------------------------------------------------------
-- Small instance helpers
---------------------------------------------------------------------------------------------------
local function new(class, props, children)
	local inst = Instance.new(class)
	local parent
	if props then
		for k, v in pairs(props) do
			if k == "Parent" then parent = v else inst[k] = v end
		end
	end
	if children then
		for _, child in ipairs(children) do child.Parent = inst end
	end
	if parent then inst.Parent = parent end
	return inst
end

local function corner(r) return new("UICorner", { CornerRadius = UDim.new(0, r) }) end
local function stroke(color, thickness, transparency)
	return new("UIStroke", { Color = color, Thickness = thickness or 1, Transparency = transparency or 0 })
end
local function padding(l, t, r, b)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t),
		PaddingRight = UDim.new(0, r), PaddingBottom = UDim.new(0, b),
	})
end
local function list(pad, dir)
	return new("UIListLayout", {
		Padding = UDim.new(0, pad or 0), SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = dir or Enum.FillDirection.Vertical,
	})
end

local fontCache = {}
local function fontFace(weight)
	local f = fontCache[weight]
	if not f then
		local ok, face = pcall(Font.new, CONFIG.FontFamily, Enum.FontWeight[weight], Enum.FontStyle.Normal)
		f = ok and face or Font.fromEnum(Enum.Font.Gotham)
		fontCache[weight] = f
	end
	return f
end

local function text(parent, str, o)
	o = o or {}
	return new("TextLabel", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Text = str, TextColor3 = o.Color or ink.bright,
		TextSize = o.TS or 13, FontFace = fontFace(o.Weight or "Medium"),
		TextXAlignment = o.Align or Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = o.Truncate or Enum.TextTruncate.None,
		Size = o.Size or UDim2.fromScale(1, 1), Position = o.Pos or UDim2.new(),
		AnchorPoint = o.Anchor or Vector2.zero, AutomaticSize = o.Auto or Enum.AutomaticSize.None,
		ZIndex = o.Z or 1, Parent = parent,
	})
end

local function tween(inst, props, time, style)
	local t = TweenService:Create(inst, TweenInfo.new(time or 0.12, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function setProps(inst, props, instant, time)
	if instant or not Library.Animations then
		for k, v in pairs(props) do inst[k] = v end
	else
		tween(inst, props, time)
	end
end

local function inside(gui, pos)
	local p, s = gui.AbsolutePosition, gui.AbsoluteSize
	return pos.X >= p.X and pos.X <= p.X + s.X and pos.Y >= p.Y and pos.Y <= p.Y + s.Y
end

local function bindAccent(fn)
	table.insert(Library.AccentBinders, fn)
	fn(Library.Accent)
end

function Library:SetAccent(color)
	self.Accent = color
	for _, fn in ipairs(self.AccentBinders) do pcall(fn, color) end
end

local function makeDrag(gui, onDrag, onEnd)
	connect(gui.InputBegan, function(input)
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
		if onDrag(input.Position) == false then return end
		local sf = gui:FindFirstAncestorWhichIsA("ScrollingFrame")
		if sf then sf.ScrollingEnabled = false end
		local moveConn, endConn
		local stopped = false
		local function stop()
			if stopped then return end
			stopped = true
			if moveConn then moveConn:Disconnect() end
			if endConn then endConn:Disconnect() end
			if sf then sf.ScrollingEnabled = true end
			if onEnd then onEnd() end
		end
		moveConn = connect(UIS.InputChanged, function(i)
			if i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch then
				if onDrag(i.Position) == false then stop() end
			end
		end)
		endConn = connect(UIS.InputEnded, function(i)
			if i.UserInputType == t then stop() end
		end)
	end)
end

---------------------------------------------------------------------------------------------------
-- Keys
---------------------------------------------------------------------------------------------------
local MOUSE = {
	MouseButton1 = Enum.UserInputType.MouseButton1,
	MouseButton2 = Enum.UserInputType.MouseButton2,
	MouseButton3 = Enum.UserInputType.MouseButton3,
}
local KEY_LABELS = {
	None = "None", MouseButton1 = "M1", MouseButton2 = "M2", MouseButton3 = "M3",
	LeftAlt = "LAlt", RightAlt = "RAlt", LeftShift = "LShift", RightShift = "RShift",
	LeftControl = "LCtrl", RightControl = "RCtrl", Return = "Enter", Space = "Space",
}
local function keyLabel(name) return KEY_LABELS[name] or tostring(name) end
local function validKey(name)
	if type(name) ~= "string" then return false end
	if name == "None" or MOUSE[name] then return true end
	return Enum.KeyCode:FromName(name) ~= nil
end

function Library:IsDown(flag)
	local key = self.Flags[flag]
	if type(key) ~= "string" or key == "None" then return false end
	if MOUSE[key] then return UIS:IsMouseButtonPressed(MOUSE[key]) end
	local kc = Enum.KeyCode:FromName(key)
	return kc ~= nil and UIS:IsKeyDown(kc)
end

function Library:Matches(input, flag)
	local key = self.Flags[flag]
	if type(key) ~= "string" or key == "None" then return false end
	if MOUSE[key] then return input.UserInputType == MOUSE[key] end
	return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == key
end

---------------------------------------------------------------------------------------------------
-- Value helpers
---------------------------------------------------------------------------------------------------
local function isFinite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function normBool(v) if type(v) == "boolean" then return true, v end return false end

local function hexEncode(color, alpha)
	return string.format("#%02X%02X%02X%02X", math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5),
		math.floor(color.B * 255 + 0.5), math.floor(alpha * 255 + 0.5))
end
local function hexDecode(s)
	if type(s) ~= "string" then return false end
	local r, g, b, a = string.match(s, "^#(%x%x)(%x%x)(%x%x)(%x%x)$")
	if not r then return false end
	return true, { Color = C(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)), Alpha = tonumber(a, 16) / 255 }
end
local function hexDecodeLoose(s)
	s = string.gsub(tostring(s), "%s", "")
	if string.sub(s, 1, 1) ~= "#" then s = "#" .. s end
	if #s == 7 then s = s .. "FF" end
	return hexDecode(s)
end
local function normColor(v)
	if type(v) ~= "table" or typeof(v.Color) ~= "Color3" or not isFinite(v.Alpha) then return false end
	return true, { Color = v.Color, Alpha = math.clamp(v.Alpha, 0, 1) }
end

local function toList(v)
	if v == nil then return nil end
	if type(v) == "string" then return { v } end
	return v
end

---------------------------------------------------------------------------------------------------
-- Elements: registry, dependencies, callbacks
---------------------------------------------------------------------------------------------------
local ElementMT = {}
ElementMT.__index = ElementMT

local function allDepsMet(el)
	if not el.Depends then return true end
	for _, f in ipairs(el.Depends) do
		if not Library.Flags[f] then return false end
	end
	return true
end

local function applyDisabled(el, instant)
	local off = (not allDepsMet(el)) or el.ForceDisabled == true
	if el.Disabled == off then return end
	el.Disabled = off
	if el.Row then setProps(el.Row, { GroupTransparency = off and 0.55 or 0 }, instant, 0.12) end
end

function Library:_changed(flag)
	local deps = self.Dependents[flag]
	if deps then
		for _, el in ipairs(deps) do applyDisabled(el) end
	end
	local hook = self._builtin[flag]
	if hook then hook(self.Flags[flag]) end
end

function ElementMT:Get() return Library.Flags[self.Flag] end
function ElementMT:Set(value, silent)
	local ok, v = self.Normalize(value)
	if not ok then return false end
	if type(v) ~= "table" and Library.Flags[self.Flag] == v then return true end
	Library.Flags[self.Flag] = v
	self.Apply(v, false)
	if not silent then
		for _, fn in ipairs(self.Callbacks) do task.spawn(fn, v) end
	end
	Library:_changed(self.Flag)
	return true
end
function ElementMT:OnChanged(fn) table.insert(self.Callbacks, fn) return self end
function ElementMT:SetDisabled(state) self.ForceDisabled = state applyDisabled(self) end
function ElementMT:Serialize()
	local v = Library.Flags[self.Flag]
	if self._serialize then return self._serialize(v) end
	return v
end

local function newElement(spec)
	local flag = spec.flag
	assert(type(flag) == "string" and flag ~= "", "every value widget needs a flag")
	assert(Library.Elements[flag] == nil, "duplicate flag: " .. flag)
	local o = spec.opts or {}
	local el = setmetatable({
		Kind = spec.kind, Flag = flag, Row = spec.row, Callbacks = {}, Depends = toList(o.Depends),
		Config = (o.Config ~= false), PanicValue = o.PanicValue, Normalize = spec.normalize,
		Validate = spec.validate or spec.normalize, Apply = spec.apply, _serialize = spec.serialize,
		Items = spec.items, Disabled = false, ForceDisabled = false,
	}, ElementMT)
	Library.Elements[flag] = el
	table.insert(Library.ElementOrder, el)
	for _, dep in ipairs(el.Depends or {}) do
		Library.Dependents[dep] = Library.Dependents[dep] or {}
		table.insert(Library.Dependents[dep], el)
	end
	local ok, v = el.Normalize(spec.default)
	assert(ok, "bad default for flag " .. flag)
	Library.Flags[flag] = v
	el.Apply(v, true)
	applyDisabled(el, true)
	Library:_changed(flag)
	return el
end

function Library:GetColor(flag)
	local v = self.Flags[flag]
	return v.Color, v.Alpha
end
function Library:GetChoice(flag)
	local el = self.Elements[flag]
	return el and el.Items and el.Items[self.Flags[flag]]
end
function Library:GetMulti(flag)
	local el, set = self.Elements[flag], {}
	if not el or not el.Items then return set end
	for i, name in ipairs(el.Items) do
		if bit32.band(self.Flags[flag], bit32.lshift(1, i - 1)) ~= 0 then set[name] = true end
	end
	return set
end

---------------------------------------------------------------------------------------------------
-- Popups
---------------------------------------------------------------------------------------------------
local function makePopupFrame(w, h)
	return new("Frame", {
		Name = "Popup", BackgroundColor3 = ink.card, BorderSizePixel = 0, Size = UDim2.fromOffset(w, h),
		Active = true, ZIndex = 2, Parent = Library._popupLayer,
	}, { corner(9), stroke(ink.edge, 1), new("UIScale", { Name = "UIScale", Scale = Library.Scale }) })
end

function Library:_place(frame, anchor, w, h, align)
	local layer = self._popupLayer
	local s = self.Scale
	local lp, ls = layer.AbsolutePosition, layer.AbsoluteSize
	local ap, asz = anchor.AbsolutePosition, anchor.AbsoluteSize
	local pw, ph, gap = w * s, h * s, 6 * s
	local x = (align == "right") and (ap.X + asz.X - pw) or ap.X
	x = math.clamp(x, lp.X, math.max(lp.X, lp.X + ls.X - pw))
	local y = ap.Y + asz.Y + gap
	if y + ph > lp.Y + ls.Y and ap.Y - gap - ph >= lp.Y then y = ap.Y - gap - ph end
	frame.Size = UDim2.fromOffset(w, h)
	frame.UIScale.Scale = s
	frame.Position = UDim2.fromOffset(x - lp.X, y - lp.Y)
end

function Library:_closePopup()
	if self._popup then
		if self._popupTransient then self._popup:Destroy() else self._popup.Visible = false end
		self._popup = nil
	end
	self._popupOwner = nil
	if self._blocker then self._blocker.Visible = false end
end

function Library:_openPopup(anchor, w, h, align, build)
	self:_closePopup()
	local frame = makePopupFrame(w, h)
	build(frame)
	self:_place(frame, anchor, w, h, align)
	self._popup, self._popupTransient, self._popupOwner = frame, true, anchor
	self._blocker.Visible = true
end

function Library:_openPersistent(frame, anchor, w, h, align)
	self:_closePopup()
	self:_place(frame, anchor, w, h, align)
	frame.Visible = true
	self._popup, self._popupTransient, self._popupOwner = frame, false, anchor
	self._blocker.Visible = true
end

---------------------------------------------------------------------------------------------------
-- Container: card body / popup panel with Add* widget methods
---------------------------------------------------------------------------------------------------
local Container = {}
Container.__index = Container

local function newContainer(body, startOrder)
	return setmetatable({ Body = body, Order = startOrder or 0 }, Container)
end

function Container:_next()
	self.Order += 1
	return self.Order
end

function Container:_row(height)
	return new("CanvasGroup", {
		Name = "Row", BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, height), LayoutOrder = self:_next(), Parent = self.Body,
	})
end

local function rightHolder(row)
	return new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 2, Parent = row,
	}, { new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8),
	}) })
end

local function fullButton(parent, z)
	return new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		ZIndex = z or 1, Parent = parent,
	})
end

local function chevron(parent, color)
	local holder = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.fromOffset(12, 12), AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0), Parent = parent,
	})
	for _, s in ipairs({ { -1.9, 45 }, { 1.9, -45 } }) do
		new("Frame", {
			BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.fromOffset(6, 2),
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, s[1], 0.5, 0), Rotation = s[2], Parent = holder,
		}, { corner(1) })
	end
end

local function checker(parent, w, h, tile, light, z)
	local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = z or 1, Parent = parent })
	for r = 0, math.ceil(h / tile) - 1 do
		for c = 0, math.ceil(w / tile) - 1 do
			if (r + c) % 2 == 1 then
				new("Frame", {
					BackgroundColor3 = light, BorderSizePixel = 0, Position = UDim2.fromOffset(c * tile, r * tile),
					Size = UDim2.fromOffset(tile, tile), ZIndex = z or 1, Parent = holder,
				})
			end
		end
	end
	return holder
end

local function buildBind(parent, flag, default, width, order, o)
	local chip = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = ink.raised, Size = UDim2.fromOffset(width or 44, 20),
		LayoutOrder = order or 1, Parent = parent,
	}, { corner(5) })
	local outline = stroke(ink.muted, 1)
	outline.Enabled = false
	outline.Parent = chip
	local lbl = text(chip, "", { Color = ink.label, TS = 12.5, Align = Enum.TextXAlignment.Center,
		Truncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, -4, 1, 0), Pos = UDim2.fromOffset(2, 0) })
	local listening = false
	local hover = false
	local function paint()
		chip.BackgroundColor3 = (hover or listening) and ink.hover or ink.raised
		lbl.Text = listening and "..." or keyLabel(Library.Flags[flag])
	end
	local el = newElement({
		kind = "bind", flag = flag, opts = o, default = default,
		normalize = function(v) if validKey(v) then return true, v end return false end,
		apply = function() paint() end,
	})
	connect(chip.MouseEnter, function() hover = true paint() end)
	connect(chip.MouseLeave, function() hover = false paint() end)
	connect(chip.MouseButton1Click, function()
		if Library.Binding or el.Disabled then return end
		Library.Binding, listening = true, true
		outline.Enabled = true
		paint()
		local conn
		local function finish(newKey)
			if conn then conn:Disconnect() end
			listening = false
			outline.Enabled = false
			task.defer(function() Library.Binding = false end)
			if newKey then el:Set(newKey) end
			paint()
		end
		conn = connect(UIS.InputBegan, function(input)
			local t = input.UserInputType
			if t == Enum.UserInputType.Keyboard then
				if input.KeyCode == Enum.KeyCode.Escape then finish(nil)
				elseif input.KeyCode ~= Enum.KeyCode.Unknown then finish(input.KeyCode.Name) end
			elseif t == Enum.UserInputType.MouseButton1 then
				if inside(chip, input.Position) then finish("MouseButton1") else finish(nil) end
			elseif t == Enum.UserInputType.MouseButton2 or t == Enum.UserInputType.MouseButton3 then
				finish(t.Name)
			end
		end)
	end)
	return el
end

local function openPicker(anchor, el)
	local cur = Library.Flags[el.Flag]
	local h, s, v = cur.Color:ToHSV()
	local alpha = cur.Alpha
	Library:_openPopup(anchor, 212, 236, "right", function(pop)
		local sv = new("Frame", {
			BackgroundColor3 = Color3.fromHSV(h, 1, 1), BorderSizePixel = 0, Size = UDim2.fromOffset(200, 140),
			Position = UDim2.fromOffset(6, 6), ClipsDescendants = true, Parent = pop,
		}, { corner(6) })
		new("Frame", { BackgroundColor3 = ink.white, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Parent = sv },
			{ new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }) }) })
		new("Frame", { BackgroundColor3 = C(0, 0, 0), BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Parent = sv },
			{ new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }) })
		local svCursor = new("Frame", {
			BackgroundTransparency = 1, Size = UDim2.fromOffset(10, 10), AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 3, Parent = sv,
		}, { corner(5), stroke(ink.white, 2) })

		local hue = new("Frame", {
			BackgroundColor3 = ink.white, BorderSizePixel = 0, Size = UDim2.fromOffset(200, 12),
			Position = UDim2.fromOffset(6, 154), Parent = pop,
		}, { corner(6), new("UIGradient", { Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, C(255, 0, 0)), ColorSequenceKeypoint.new(1 / 6, C(255, 255, 0)),
			ColorSequenceKeypoint.new(2 / 6, C(0, 255, 0)), ColorSequenceKeypoint.new(3 / 6, C(0, 255, 255)),
			ColorSequenceKeypoint.new(4 / 6, C(0, 0, 255)), ColorSequenceKeypoint.new(5 / 6, C(255, 0, 255)),
			ColorSequenceKeypoint.new(1, C(255, 0, 0)) }) }) })
		local hueCursor = new("Frame", {
			BackgroundColor3 = ink.white, Size = UDim2.fromOffset(4, 16), AnchorPoint = Vector2.new(0.5, 0.5), Parent = hue,
		}, { corner(2), stroke(ink.dark, 1) })

		local alphaBar = new("Frame", {
			BackgroundColor3 = ink.dark, BorderSizePixel = 0, Size = UDim2.fromOffset(200, 12),
			Position = UDim2.fromOffset(6, 174), ClipsDescendants = true, Parent = pop,
		}, { corner(6) })
		checker(alphaBar, 200, 12, 6, C(108, 110, 120), 1)
		local alphaFill = new("Frame", {
			BackgroundColor3 = cur.Color, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = alphaBar,
		}, { new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }) })
		local alphaCursor = new("Frame", {
			BackgroundColor3 = ink.white, Size = UDim2.fromOffset(4, 16), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 3, Parent = alphaBar,
		}, { corner(2), stroke(ink.dark, 1) })

		local hexBox = new("TextBox", {
			BackgroundColor3 = ink.raised, ClearTextOnFocus = false, Text = "", TextColor3 = ink.bright, TextSize = 13,
			FontFace = fontFace("Medium"), Size = UDim2.fromOffset(200, 24), Position = UDim2.fromOffset(6, 198), Parent = pop,
		}, { corner(8) })

		local function refresh()
			sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
			svCursor.Position = UDim2.fromScale(s, 1 - v)
			hueCursor.Position = UDim2.fromScale(h, 0.5)
			alphaFill.BackgroundColor3 = Color3.fromHSV(h, s, v)
			alphaCursor.Position = UDim2.fromScale(alpha, 0.5)
			hexBox.Text = hexEncode(Color3.fromHSV(h, s, v), alpha)
		end
		local function commit() el:Set({ Color = Color3.fromHSV(h, s, v), Alpha = alpha }) refresh() end
		local function frac(gui, pos, axis)
			local p, sz = gui.AbsolutePosition[axis], gui.AbsoluteSize[axis]
			return math.clamp((pos[axis] - p) / math.max(sz, 1), 0, 1)
		end
		makeDrag(sv, function(pos) s = frac(sv, pos, "X") v = 1 - frac(sv, pos, "Y") commit() end)
		makeDrag(hue, function(pos) h = frac(hue, pos, "X") commit() end)
		makeDrag(alphaBar, function(pos) alpha = frac(alphaBar, pos, "X") commit() end)
		connect(hexBox.FocusLost, function()
			local ok, parsed = hexDecodeLoose(hexBox.Text)
			if ok then
				h, s, v = parsed.Color:ToHSV()
				alpha = parsed.Alpha
				commit()
			else
				refresh()
			end
		end)
		refresh()
	end)
end

local function buildSwatch(parent, flag, default, order, o)
	local btn = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = ink.dark, Size = UDim2.fromOffset(23, 14),
		LayoutOrder = order or 1, ClipsDescendants = true, Parent = parent,
	}, { corner(4) })
	local ring = stroke(ink.label, 1)
	ring.Enabled = false
	ring.Parent = btn
	local tiles = checker(btn, 23, 14, 4, C(108, 110, 120), 1)
	local layer = new("Frame", { BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = btn })
	local el
	el = newElement({
		kind = "color", flag = flag, opts = o, default = default, normalize = normColor,
		validate = hexDecode,
		serialize = function(v) return hexEncode(v.Color, v.Alpha) end,
		apply = function(v)
			layer.BackgroundColor3 = v.Color
			layer.BackgroundTransparency = 1 - v.Alpha
			tiles.Visible = v.Alpha < 1
		end,
	})
	connect(btn.MouseEnter, function() ring.Enabled = true end)
	connect(btn.MouseLeave, function() ring.Enabled = false end)
	connect(btn.MouseButton1Click, function()
		if el.Disabled then return end
		if Library._popupOwner == btn then Library:_closePopup() return end
		openPicker(btn, el)
		Library._popupOwner = btn
	end)
	return el
end

function Container:AddToggle(flag, o)
	o = o or {}
	local row = self:_row(26)
	local title = text(row, o.Text or flag, { Color = ink.muted, Size = UDim2.new(1, -60, 1, 0) })
	local hit = fullButton(row, 1)
	local right = rightHolder(row)
	local addonDeps = o.Depends

	if o.Gear then
		local gear = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(22, 22),
			LayoutOrder = 1, Parent = right,
		})
		local glyph
		if Icons.gear then
			glyph = new("ImageLabel", { BackgroundTransparency = 1, Image = Icons.gear, ImageColor3 = ink.faint,
				Size = UDim2.fromOffset(14, 14), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = gear })
		else
			glyph = text(gear, "...", { Color = ink.faint, TS = 13, Align = Enum.TextXAlignment.Center })
		end
		local panelW, panelH = o.Gear.Width or 190, o.Gear.Height or 96
		local panel = makePopupFrame(panelW, panelH)
		panel.Visible = false
		padding(12, 10, 12, 10).Parent = panel
		list(6).Parent = panel
		local pc = newContainer(panel)
		pc:AddTitle(o.Gear.Title or "Settings")
		o.Gear.Build(pc)
		connect(gear.MouseEnter, function()
			if Icons.gear then glyph.ImageColor3 = ink.label else glyph.TextColor3 = ink.label end
		end)
		connect(gear.MouseLeave, function()
			if Icons.gear then glyph.ImageColor3 = ink.faint else glyph.TextColor3 = ink.faint end
		end)
		connect(gear.MouseButton1Click, function()
			if Library._popupOwner == gear then Library:_closePopup() return end
			Library:_openPersistent(panel, gear, panelW, panelH, "right")
		end)
	end
	if o.Color then
		buildSwatch(right, o.Color.Flag, o.Color.Default or { Color = ink.bright, Alpha = 1 }, 2, { Depends = addonDeps })
	end
	if o.Bind then
		buildBind(right, o.Bind.Flag, o.Bind.Default or "None", o.Bind.Width or 44, 3, { Depends = addonDeps })
	end

	local track = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = ink.raised, Size = UDim2.fromOffset(38, 22),
		LayoutOrder = 99, Parent = right,
	}, { corner(11) })
	local knob = new("Frame", {
		BackgroundColor3 = ink.grey, Size = UDim2.fromOffset(17, 17), AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2.5, 0.5, 0), Parent = track,
	}, { corner(9) })
	local hover = false
	local function paint(instant)
		local on = Library.Flags[flag]
		setProps(track, { BackgroundColor3 = on and Library.Accent or (hover and ink.hover or ink.raised) }, instant)
		setProps(knob, { Position = UDim2.new(0, 2.5 + (on and 16 or 0), 0.5, 0), BackgroundColor3 = on and ink.knob or ink.grey }, instant)
		title.TextColor3 = on and ink.bright or ink.muted
	end
	local el = newElement({
		kind = "toggle", flag = flag, opts = o, row = row, default = o.Default == true,
		normalize = normBool, apply = paint,
	})
	bindAccent(function() paint(true) end)
	local function flip()
		if el.Disabled then return end
		el:Set(not Library.Flags[flag])
	end
	connect(hit.MouseButton1Click, flip)
	connect(track.MouseButton1Click, flip)
	connect(track.MouseEnter, function() hover = true paint(false) end)
	connect(track.MouseLeave, function() hover = false paint(false) end)
	return el
end

function Container:AddCheck(flag, o)
	o = o or {}
	local row = self:_row(26)
	local box = new("Frame", {
		BackgroundColor3 = ink.raised, Size = UDim2.fromOffset(18, 18), AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0), Parent = row,
	}, { corner(6) })
	local edge = stroke(ink.edge, 1)
	edge.Parent = box
	local mark = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = box })
	local function arm(len, cx, cy, rot)
		new("Frame", {
			BackgroundColor3 = ink.knob, BorderSizePixel = 0, Size = UDim2.fromOffset(len, 2),
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, cx, 0.5, cy), Rotation = rot, Parent = mark,
		}, { corner(1) })
	end
	arm(6.6, -3.2, 1.65, 44)
	arm(11.8, 1.85, -0.35, -47.4)
	local title = text(row, o.Text or flag, { Color = ink.muted, Pos = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -28, 1, 0) })
	local right = rightHolder(row)
	local hit = fullButton(row, 1)
	local hover = false
	local function paint(instant)
		local on = Library.Flags[flag]
		setProps(box, { BackgroundColor3 = on and Library.Accent or (hover and ink.hover or ink.raised) }, instant)
		edge.Enabled = not on
		mark.Visible = on and true or false
		title.TextColor3 = on and ink.bright or ink.muted
	end
	local el = newElement({
		kind = "check", flag = flag, opts = o, row = row, default = o.Default == true, normalize = normBool, apply = paint,
	})
	bindAccent(function() paint(true) end)
	if o.Color then
		buildSwatch(right, o.Color.Flag, o.Color.Default or { Color = ink.bright, Alpha = 1 }, 1, { Depends = o.Depends })
	end
	connect(hit.MouseButton1Click, function()
		if el.Disabled then return end
		el:Set(not Library.Flags[flag])
	end)
	connect(hit.MouseEnter, function() hover = true paint(false) end)
	connect(hit.MouseLeave, function() hover = false paint(false) end)
	return el
end

local function sliderBase(self, o)
	local row = self:_row(40)
	text(row, o.Text or "", { Color = ink.label, Size = UDim2.new(0.6, 0, 0, 16) })
	local valueLabel = text(row, "", { Color = ink.muted, Size = UDim2.new(0.4, 0, 0, 16), Pos = UDim2.new(0.6, 0, 0, 0),
		Align = Enum.TextXAlignment.Right })
	local bar = new("Frame", {
		BackgroundColor3 = ink.edge, BorderSizePixel = 0, Size = UDim2.new(1, -16, 0, 6), Position = UDim2.fromOffset(8, 27), Parent = row,
	}, { corner(3) })
	local fill = new("Frame", { BackgroundColor3 = Library.Accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), Parent = bar }, { corner(3) })
	local function handle()
		return new("Frame", {
			BackgroundColor3 = ink.white, Size = UDim2.fromOffset(14, 14), AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0, 0.5), ZIndex = 2, Parent = bar,
		}, { corner(7), new("Frame", {
			BackgroundColor3 = ink.dark, Size = UDim2.fromOffset(5, 5), AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5), Parent = nil,
		}, { corner(3) }) })
	end
	local hit = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.fromOffset(0, 19), ZIndex = 3, Parent = row,
	})
	return row, valueLabel, bar, fill, handle, hit
end

function Container:AddSlider(flag, o)
	o = o or {}
	local lo, hi = o.Min or 0, o.Max or 100
	local fmt = o.Format or "%.0f"
	local prec = tonumber(string.match(fmt, "%%%.(%d)f")) or 0
	local step = 10 ^ -prec
	local row, valueLabel, bar, fill, handle, hit = sliderBase(self, o)
	local knob = handle()
	local dot = knob:FindFirstChildOfClass("Frame")
	if dot then dot.Parent = knob end
	local function frac(v) return math.clamp((v - lo) / (hi - lo), 0, 1) end
	local el = newElement({
		kind = "slider", flag = flag, opts = o, row = row, default = o.Default or lo,
		normalize = function(v) if not isFinite(v) then return false end return true, math.clamp(v, lo, hi) end,
		validate = function(v) if not isFinite(v) or v < lo or v > hi then return false end return true, v end,
		apply = function(v)
			fill.Size = UDim2.fromScale(frac(v), 1)
			knob.Position = UDim2.fromScale(frac(v), 0.5)
			valueLabel.Text = string.format(fmt, v)
		end,
	})
	bindAccent(function(c) fill.BackgroundColor3 = c end)
	makeDrag(hit, function(pos)
		if el.Disabled then return false end
		local a = math.clamp((pos.X - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		local v = lo + (hi - lo) * a
		v = lo + math.floor((v - lo) / step + 0.5) * step
		el:Set(math.clamp(v, lo, hi))
	end)
	return el
end

function Container:AddRange(flag, o)
	o = o or {}
	local lo, hi = o.Min or 0, o.Max or 100
	local fmt = o.Format or "%.0f"
	local prec = tonumber(string.match(fmt, "%%%.(%d)f")) or 0
	local step = 10 ^ -prec
	local row, valueLabel, bar, fill, handle, hit = sliderBase(self, o)
	local k1, k2 = handle(), handle()
	for _, k in ipairs({ k1, k2 }) do
		local dot = k:FindFirstChildOfClass("Frame")
		if dot then dot.Parent = k end
	end
	local function frac(v) return math.clamp((v - lo) / (hi - lo), 0, 1) end
	local function norm(v)
		if type(v) ~= "table" or not isFinite(v[1]) or not isFinite(v[2]) then return false end
		local a, b = math.clamp(v[1], lo, hi), math.clamp(v[2], lo, hi)
		if a > b then a, b = b, a end
		return true, { a, b }
	end
	local el = newElement({
		kind = "range", flag = flag, opts = o, row = row, default = o.Default or { lo, hi },
		normalize = norm,
		validate = function(v)
			if type(v) ~= "table" or not isFinite(v[1]) or not isFinite(v[2]) then return false end
			if v[1] < lo or v[2] > hi or v[1] > v[2] then return false end
			return true, { v[1], v[2] }
		end,
		apply = function(v)
			local a, b = frac(v[1]), frac(v[2])
			fill.Position = UDim2.fromScale(a, 0)
			fill.Size = UDim2.fromScale(b - a, 1)
			k1.Position = UDim2.fromScale(a, 0.5)
			k2.Position = UDim2.fromScale(b, 0.5)
			valueLabel.Text = string.format(fmt, v[1]) .. " \u{2013} " .. string.format(fmt, v[2])
		end,
	})
	bindAccent(function(c) fill.BackgroundColor3 = c end)
	local active
	makeDrag(hit, function(pos)
		if el.Disabled then return false end
		local a = math.clamp((pos.X - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		local cur = Library.Flags[flag]
		if not active then
			local pa, pb = frac(cur[1]), frac(cur[2])
			local da, db = math.abs(a - pa), math.abs(a - pb)
			active = (da < db or (da == db and a <= pa)) and 1 or 2
		end
		local v = lo + (hi - lo) * a
		v = math.clamp(lo + math.floor((v - lo) / step + 0.5) * step, lo, hi)
		local nv = { cur[1], cur[2] }
		if active == 1 then nv[1] = math.min(v, cur[2]) else nv[2] = math.max(v, cur[1]) end
		el:Set(nv)
	end, function() active = nil end)
	return el
end

local function choiceRow(self, flag, o, multi)
	o = o or {}
	local items = o.Items or {}
	local n = #items
	local fieldW = 124
	local row = self:_row(26)
	text(row, o.Text or flag, { Color = ink.label, Size = UDim2.new(1, -fieldW - 8, 1, 0) })
	local field = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = ink.raised, Size = UDim2.fromOffset(fieldW, 24),
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Parent = row,
	}, { corner(8) })
	local preview = text(field, "", { Color = ink.bright, Pos = UDim2.fromOffset(9, 0), Size = UDim2.new(1, -30, 1, 0),
		Truncate = Enum.TextTruncate.AtEnd })
	chevron(field, ink.muted)
	local function previewText(v)
		if not multi then return items[v] or "None" end
		local parts = {}
		for i, name in ipairs(items) do
			if bit32.band(v, bit32.lshift(1, i - 1)) ~= 0 then table.insert(parts, name) end
		end
		return #parts > 0 and table.concat(parts, ", ") or "None"
	end
	local maxMask = 2 ^ n
	local el = newElement({
		kind = multi and "multi" or "dropdown", flag = flag, opts = o, row = row, items = items,
		default = o.Default or (multi and 0 or 1),
		normalize = function(v)
			if type(v) ~= "number" or v % 1 ~= 0 then return false end
			if multi then
				if v < 0 or v >= maxMask then return false end
			else
				if v < 1 or v > n then return false end
			end
			return true, v
		end,
		apply = function(v) preview.Text = previewText(v) end,
	})
	connect(field.MouseEnter, function() if not el.Disabled then field.BackgroundColor3 = ink.hover end end)
	connect(field.MouseLeave, function() field.BackgroundColor3 = ink.raised end)
connect(field.MouseButton1Click, function()
		if el.Disabled then return end
		if Library._popupOwner == field then Library:_closePopup() return end
		local rowH = 21
		local gapH = 3
		local padV = 6
		local fullH = padV * 2 + n * rowH + math.max(n - 1, 0) * gapH
		local maxPopupH = 210
		local isScrollable = fullH > maxPopupH
		local h = isScrollable and maxPopupH or fullH

		Library:_openPopup(field, fieldW, h, "left", function(pop)
			local listParent = pop
			if isScrollable then
				local scroll = new("ScrollingFrame", {
					Name = "DropdownScroll",
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.new(1, -4, 1, -padV * 2),
					Position = UDim2.fromOffset(0, padV),
					CanvasSize = UDim2.new(0, 0, 0, n * rowH + math.max(n - 1, 0) * gapH),
					ScrollBarThickness = 3,
					ScrollBarImageColor3 = ink.edge,
					ScrollingDirection = Enum.ScrollingDirection.Y,
					ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
					Parent = pop,
				})
				padding(6, 0, 4, 0).Parent = scroll
				list(gapH).Parent = scroll
				listParent = scroll
			else
				padding(padV, padV, padV, padV).Parent = pop
				list(gapH).Parent = pop
			end

			local buttons = {}
			local function refreshAll()
				for i, b in ipairs(buttons) do
					local selected
					if multi then selected = bit32.band(Library.Flags[flag], bit32.lshift(1, i - 1)) ~= 0
					else selected = Library.Flags[flag] == i end
					b.BackgroundTransparency = selected and 0 or 1
				end
			end

			for i, name in ipairs(items) do
				local b = new("TextButton", {
					Text = "",
					AutoButtonColor = false,
					BackgroundColor3 = ink.raised,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, 0, 0, rowH),
					LayoutOrder = i,
					Parent = listParent,
				}, { corner(6) })
				text(b, name, {
					Pos = UDim2.fromOffset(8, 0),
					Size = UDim2.new(1, -8, 1, 0),
					Truncate = Enum.TextTruncate.AtEnd,
				})
				buttons[i] = b
				connect(b.MouseEnter, function() b.BackgroundTransparency = 0 b.BackgroundColor3 = ink.hover end)
				connect(b.MouseLeave, function() b.BackgroundTransparency = 1 b.BackgroundColor3 = ink.raised refreshAll() end)
				connect(b.MouseButton1Click, function()
					if multi then
						el:Set(bit32.bxor(Library.Flags[flag], bit32.lshift(1, i - 1)))
						refreshAll()
					else
						el:Set(i)
						Library:_closePopup()
					end
				end)
			end
			refreshAll()
		end)
		Library._popupOwner = field
	end)
	return el
end

function Container:AddDropdown(flag, o) return choiceRow(self, flag, o, false) end
function Container:AddMulti(flag, o) return choiceRow(self, flag, o, true) end

function Container:AddBindRow(flag, o)
	o = o or {}
	local row = self:_row(26)
	text(row, o.Text or flag, { Color = ink.label })
	return buildBind(rightHolder(row), flag, o.Default or "None", o.Width or 44, 1, o)
end

function Container:AddColorRow(flag, o)
	o = o or {}
	local row = self:_row(26)
	text(row, o.Text or flag, { Color = ink.label })
	return buildSwatch(rightHolder(row), flag, o.Default or { Color = ink.bright, Alpha = 1 }, 1, o)
end

function Container:AddAccentPresets(flag)
	local presets = { ink.bright, C(125, 211, 252), C(190, 242, 100), C(253, 164, 175), C(253, 224, 71), C(196, 181, 253) }
	local row = self:_row(30)
	local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = row }, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	local rings = {}
	local function refresh()
		local cur = Library.Flags[flag] and Library.Flags[flag].Color
		for i, ring in ipairs(rings) do ring.Enabled = (cur == presets[i]) end
	end
	for i, color in ipairs(presets) do
		local b = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = color, Size = UDim2.fromOffset(18, 18),
			LayoutOrder = i, Parent = holder,
		}, { corner(9) })
		local ring = stroke(ink.bright, 1.3)
		ring.Enabled = false
		ring.Parent = b
		rings[i] = ring
		connect(b.MouseButton1Click, function()
			local el = Library.Elements[flag]
			if el then el:Set({ Color = color, Alpha = 1 }) end
		end)
	end
	local el = Library.Elements[flag]
	if el then el:OnChanged(refresh) end
	refresh()
end

function Container:AddButtons(defs)
	local row = self:_row(30)
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder, Parent = row })
	local n = #defs
	local objs = {}
	for i, d in ipairs(defs) do
		local style = d.Style or "Normal"
		local btn = new("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = ink.raised,
			Size = UDim2.new(1 / n, -(8 * (n - 1)) / n, 1, 0), LayoutOrder = i, Parent = row,
		}, { corner(15) })
		local inner = new("Frame", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, Parent = btn,
		}, { new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 7),
			VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }) })
		local img
		if d.Icon and Icons[d.Icon] then
			img = new("ImageLabel", { BackgroundTransparency = 1, Image = Icons[d.Icon], Size = UDim2.fromOffset(14, 14),
				LayoutOrder = 1, Parent = inner })
		end
		local lbl = text(inner, d.Text or "", { Size = UDim2.new(0, 0, 1, 0), Auto = Enum.AutomaticSize.X })
		lbl.LayoutOrder = 2
		local obj = { Button = btn, Label = lbl, Disabled = false }
		local hover = false
		local function paint()
			local bg
			if style == "Primary" then bg = hover and Library.Accent:Lerp(ink.white, 0.35) or Library.Accent
			else bg = hover and ink.hover or ink.raised end
			local fg
			if obj.Disabled then fg = ink.faint
			elseif style == "Primary" then fg = ink.dark
			elseif style == "Danger" then fg = ink.danger
			else fg = ink.label end
			btn.BackgroundColor3 = (hover and obj.Disabled) and ink.raised or bg
			lbl.TextColor3 = fg
			if img then img.ImageColor3 = fg end
		end
		function obj:SetDisabled(state) self.Disabled = state paint() end
		function obj:SetText(str) lbl.Text = str end
		bindAccent(function() paint() end)
		connect(btn.MouseEnter, function() hover = true paint() end)
		connect(btn.MouseLeave, function() hover = false paint() end)
		connect(btn.MouseButton1Click, function()
			if obj.Disabled then return end
			if d.Callback then task.spawn(d.Callback) end
		end)
		objs[i] = obj
	end
	return objs
end

function Container:AddInput(o)
	o = o or {}
	local row = self:_row(30)
	local frame = new("Frame", { BackgroundColor3 = ink.raised, Size = UDim2.fromScale(1, 1), Parent = row }, { corner(8) })
	local ring = stroke(ink.muted, 1)
	ring.Enabled = false
	ring.Parent = frame
	local box = new("TextBox", {
		BackgroundTransparency = 1, ClearTextOnFocus = false, Text = o.Text or "", PlaceholderText = o.Placeholder or "",
		PlaceholderColor3 = ink.faint, TextColor3 = ink.bright, TextSize = 13, FontFace = fontFace("Medium"),
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -24, 1, 0), Position = UDim2.fromOffset(12, 0), Parent = frame,
	})
	connect(box.Focused, function() ring.Enabled = true end)
	connect(box.FocusLost, function() ring.Enabled = false end)
	return box
end

function Container:AddTitle(str)
	local row = self:_row(22)
	text(row, str, { Weight = "SemiBold", TS = 14 })
	return row
end

function Container:AddLabel(str, o)
	o = o or {}
	local row = self:_row(o.Height or 30)
	local lbl = text(row, str, { Color = ink.muted, TS = 12, Weight = "Regular" })
	lbl.TextWrapped = true
	lbl.TextYAlignment = Enum.TextYAlignment.Top
	return lbl
end

function Container:AddConfigList()
	local box = new("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 192), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3, ScrollBarImageColor3 = ink.edge,
		ScrollingDirection = Enum.ScrollingDirection.Y, LayoutOrder = self:_next(), Parent = self.Body,
	}, { list(2) })
	local empty = text(box, "No configs saved yet.", { Color = ink.muted, TS = 12, Weight = "Regular", Size = UDim2.new(1, 0, 0, 24) })
	local rows = {}
	local ui = {}
	function ui.SetItems(names)
		for _, r in pairs(rows) do r:Destroy() end
		rows = {}
		empty.Visible = #names == 0
		for i, name in ipairs(names) do
			local b = new("TextButton", {
				Text = "", AutoButtonColor = false, BackgroundColor3 = ink.raised, BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 30), LayoutOrder = i, Parent = box,
			}, { corner(7) })
			local x = 10
			if Icons.folder then
				new("ImageLabel", { BackgroundTransparency = 1, Image = Icons.folder, ImageColor3 = ink.muted,
					Size = UDim2.fromOffset(14, 14), AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Parent = b })
				x = 30
			end
			local lbl = text(b, name, { Color = ink.label, Pos = UDim2.fromOffset(x, 0), Size = UDim2.new(1, -x, 1, 0),
				Truncate = Enum.TextTruncate.AtEnd })
			rows[name] = b
			connect(b.MouseButton1Click, function() Library:_selectConfig(name) end)
			connect(b.MouseEnter, function() b.BackgroundTransparency = 0 end)
			connect(b.MouseLeave, function() b.BackgroundTransparency = (Library.SelectedConfig == name) and 0 or 1 end)
			b:SetAttribute("n", name)
			if Library.SelectedConfig == name then b.BackgroundTransparency = 0 lbl.TextColor3 = ink.bright end
		end
	end
	function ui.Highlight(selected)
		for name, b in pairs(rows) do
			b.BackgroundTransparency = (name == selected) and 0 or 1
			local lbl = b:FindFirstChildOfClass("TextLabel")
			if lbl then lbl.TextColor3 = (name == selected) and ink.bright or ink.label end
		end
	end
	Library.ConfigListUI = ui
	return ui
end

---------------------------------------------------------------------------------------------------
-- Tabs and windows
---------------------------------------------------------------------------------------------------
local Tab = {}
Tab.__index = Tab
local Window = {}
Window.__index = Window

function Tab:AddCard(title, side)
	side = (side == "Right") and "Right" or "Left"
	self._order[side] += 1
	local col = (side == "Right") and self.Right or self.Left
	local card = new("Frame", {
		Name = title, BackgroundColor3 = ink.card, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = self._order[side], Parent = col,
	}, { corner(16), stroke(ink.cardEdge, 1), padding(16, 14, 16, 16), list(6) })
	local head = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 0, Parent = card })
	text(head, title, { Weight = "SemiBold", TS = 14, Size = UDim2.new(1, -30, 1, 0) })
	local divider = new("Frame", { BackgroundColor3 = ink.cardEdge, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 1, -1), Parent = head })
	local toggle = new("TextButton", {
		Text = "-", AutoButtonColor = false, BackgroundTransparency = 1, TextColor3 = ink.muted, TextSize = 20,
		FontFace = fontFace("SemiBold"), Size = UDim2.fromOffset(24, 24), AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0), Parent = head,
	})
	local collapsed, saved = false, {}
	connect(toggle.MouseEnter, function() toggle.TextColor3 = ink.bright end)
	connect(toggle.MouseLeave, function() toggle.TextColor3 = ink.muted end)
	connect(toggle.MouseButton1Click, function()
		Library:_closePopup()
		collapsed = not collapsed
		if collapsed then
			table.clear(saved)
			for _, ch in ipairs(card:GetChildren()) do
				if ch:IsA("GuiObject") and ch ~= head then
					saved[ch] = ch.Visible
					ch.Visible = false
				end
			end
		else
			for ch, vis in pairs(saved) do ch.Visible = vis end
			table.clear(saved)
		end
		divider.Visible = not collapsed
		toggle.Text = collapsed and "+" or "-"
	end)
	return newContainer(card, 0)
end

function Window:SelectTab(tab)
	if self.Current == tab then return end
	Library:_closePopup()
	for _, t in ipairs(self.Tabs) do
		local on = (t == tab)
		t.Page.Visible = on
		t:_style(false)
	end
	self.Current = tab
	tab._selected = true
	tab.Page.Position = UDim2.fromOffset(0, 4)
	setProps(tab.Page, { Position = UDim2.new() }, false, 0.14)
	for _, t in ipairs(self.Tabs) do t._selected = (t == tab) t:_style(false) end
end

function Window:SelectTabByName(name)
	for _, t in ipairs(self.Tabs) do
		if t.Name == name then self:SelectTab(t) return end
	end
end

function Window:AddTab(name, iconKey)
	local tab = setmetatable({ Name = name, _order = { Left = 0, Right = 0 }, _hover = false, _selected = false }, Tab)
	local btn = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = ink.white, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 36), LayoutOrder = #self.Tabs + 1, Parent = self.Nav,
	}, { corner(10) })
	local ring = stroke(ink.white, 1, 1)
	ring.Parent = btn
	local bar = new("Frame", {
		BackgroundColor3 = Library.Accent, BorderSizePixel = 0, Size = UDim2.fromOffset(3, 16),
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 4, 0.5, 0), Visible = false, Parent = btn,
	}, { corner(2) })
	bindAccent(function(c) bar.BackgroundColor3 = c end)
	local x = 14
	local img
	if iconKey and Icons[iconKey] then
		img = new("ImageLabel", { BackgroundTransparency = 1, Image = Icons[iconKey], Size = UDim2.fromOffset(16, 16),
			AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 14, 0.5, 0), Parent = btn })
		x = 40
	end
	local lbl = text(btn, name, { Pos = UDim2.fromOffset(x, 0), Size = UDim2.new(1, -x, 1, 0) })
	tab.Button = btn
	function tab:_style(animate)
		local on, hover = self._selected, self._hover
		local color = (on or hover) and ink.bright or C(172, 172, 172)
		local props = { BackgroundTransparency = on and 0.85 or (hover and 0.94 or 1) }
		setProps(btn, props, not animate)
		ring.Transparency = on and 0.78 or 1
		bar.Visible = on
		lbl.TextColor3 = color
		if img then img.ImageColor3 = color end
	end
	connect(btn.MouseEnter, function() tab._hover = true tab:_style(true) end)
	connect(btn.MouseLeave, function() tab._hover = false tab:_style(true) end)
	connect(btn.MouseButton1Click, function() self:SelectTab(tab) end)

	local page = new("ScrollingFrame", {
		Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Visible = false,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4,
		ScrollBarImageColor3 = C(70, 72, 78), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = self.Content,
	})
	tab.Page = page
	tab.Left = new("Frame", { Name = "Left", BackgroundTransparency = 1, Size = UDim2.fromOffset(200, 0),
		AutomaticSize = Enum.AutomaticSize.Y, Parent = page }, { list(12) })
	tab.Right = new("Frame", { Name = "Right", BackgroundTransparency = 1, Size = UDim2.fromOffset(200, 0),
		AutomaticSize = Enum.AutomaticSize.Y, Parent = page }, { list(12) })
	for _, col in ipairs({ tab.Left, tab.Right }) do
		new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 4), LayoutOrder = 1000000, Parent = col })
	end
	function tab:_layout()
		local inner = Library.WinSize.X - CONFIG.SidebarWidth
		local colW = math.max(120, math.floor((inner - 16 * 2 - 16 - 8) / 2))
		self.Left.Size = UDim2.fromOffset(colW, 0)
		self.Left.Position = UDim2.fromOffset(16, 16)
		self.Right.Size = UDim2.fromOffset(colW, 0)
		self.Right.Position = UDim2.fromOffset(16 + colW + 16, 16)
	end
	tab:_layout()
	table.insert(self.Tabs, tab)
	tab:_style(false)
	if #self.Tabs == 1 then self:SelectTab(tab) end
	return tab
end

function Window:AddQuickToggle(label, flag)
	local el = Library.Elements[flag]
	assert(el, "AddQuickToggle: create the '" .. flag .. "' widget first")
	local chip = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = C(32, 33, 37), BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 28), LayoutOrder = #self.Quick:GetChildren(), Parent = self.Quick,
	}, { corner(14) })
	local outer = new("Frame", { BackgroundColor3 = C(71, 72, 76), Size = UDim2.fromOffset(11, 11), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0), Visible = false, Parent = chip }, { corner(6) })
	local dot = new("Frame", { BackgroundColor3 = ink.faint, Size = UDim2.fromOffset(6, 6), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0), Parent = chip }, { corner(3) })
	local lbl = text(chip, label, { Pos = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -30, 1, 0), TS = 12.5 })
	local hover = false
	local function paint()
		local on = Library.Flags[flag]
		chip.BackgroundTransparency = (on or hover) and 0 or 1
		outer.Visible = on and true or false
		dot.BackgroundColor3 = on and Library.Accent or ink.faint
		lbl.TextColor3 = on and ink.bright or ink.muted
	end
	el:OnChanged(paint)
	bindAccent(paint)
	connect(chip.MouseEnter, function() hover = true paint() end)
	connect(chip.MouseLeave, function() hover = false paint() end)
	connect(chip.MouseButton1Click, function() el:Set(not Library.Flags[flag]) end)
end

function Library:SetMenuVisible(state)
	self.MenuVisible = state
	local win = self.Window
	if win then
		local showWin = state and not self.Minimized
		local was = win.Frame.Visible
		win.Frame.Visible = showWin
		if showWin and not was and self.Animations then
			local us = win.Frame.UIScale
			us.Scale = self.Scale * 0.94
			tween(us, { Scale = self.Scale }, 0.2)
		end
	end
	if self._mini then self._mini.Frame.Visible = state and self.Minimized end
	if not state then self:_closePopup() end
	self:_syncBackdrop()
end

function Library:_setWinSize(size)
	local win, cam = self.Window, workspace.CurrentCamera
	if not win or not cam or not self.WinSize then return end
	local vp, f, old = cam.ViewportSize, win.Frame, self.WinSize
	local sc = math.max(self.Scale, 0.01)
	local p = f.Position
	local center = Vector2.new(p.X.Scale * vp.X + p.X.Offset, p.Y.Scale * vp.Y + p.Y.Offset)
	local topLeft = center - old * sc / 2
	local maxS = (vp - topLeft) / sc
	local minS = self.MinSize
	size = Vector2.new(
		math.floor(math.clamp(size.X, minS.X, math.max(minS.X, maxS.X))),
		math.floor(math.clamp(size.Y, minS.Y, math.max(minS.Y, maxS.Y))))
	if size == old then return end
	local d = (size - old) * sc / 2
	self.WinSize = size
	f.Size = UDim2.fromOffset(size.X, size.Y)
	f.Position = UDim2.new(p.X.Scale, p.X.Offset + d.X, p.Y.Scale, p.Y.Offset + d.Y)
	for _, t in ipairs(win.Tabs) do t:_layout() end
end

function Library:_applyScale()
	local cam = workspace.CurrentCamera
	local win = self.Window
	if not cam or not win then return end
	local vp = cam.ViewportSize
	local W, H = CONFIG.WindowSize.X, CONFIG.WindowSize.Y
	local fit = math.min(1, vp.X / W, vp.Y / H)
	self.Fit = fit
	self.Scale = math.max(0.3, math.min(fit * self.Zoom, vp.X / W, vp.Y / H))
	win.Frame.UIScale.Scale = self.Scale
	if self._popup then self:_closePopup() end
	for _, u in ipairs(self._hudScales or {}) do u.Scale = fit end
	if self.WinSize then self:_setWinSize(self.WinSize) end
end

---------------------------------------------------------------------------------------------------
-- HUD
---------------------------------------------------------------------------------------------------
function Library:_updateHud()
	if not self._hud then return end
	local f = self.Flags
	self._hud.kb.Visible = self.Loaded and (f.ui_keybinds ~= false) and #self.KeybindRows > 0
	self._hud.wm.Visible = self.Loaded and f.ui_watermark ~= false
end

function Library:AddKeybindRow(label, bindFlag, enabledFlag)
	local hud = self._hud
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = #self.KeybindRows + 1, Parent = hud.kbList })
	local name = text(row, label, { Color = ink.muted, TS = 12.5, Pos = UDim2.fromOffset(14, 0), Size = UDim2.new(0.5, 0, 1, 0) })
	local key = text(row, "", { Color = ink.muted, TS = 12, Align = Enum.TextXAlignment.Right, Pos = UDim2.new(1, -14, 0, 0),
		Anchor = Vector2.new(1, 0), Size = UDim2.new(0.3, 0, 1, 0) })
	text(row, "hold", { Color = ink.faint, TS = 10, Weight = "Regular", Align = Enum.TextXAlignment.Right,
		Pos = UDim2.new(0.7, -4, 0, 0), Anchor = Vector2.new(1, 0), Size = UDim2.new(0.2, 0, 1, 0) })
	table.insert(self.KeybindRows, { name = name, key = key, bind = bindFlag, enabled = enabledFlag })
	self:_updateHud()
end

function Library:_buildHud(gui)
	local hud = { scales = {} }
	self._hud = hud
	self._hudScales = {}
	local function scaled(frame)
		local u = new("UIScale", { Parent = frame })
		table.insert(self._hudScales, u)
		return u
	end

	hud.kb = new("Frame", {
		Name = "Keybinds", BackgroundColor3 = ink.card, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 20, 0.36, 0),
		Size = UDim2.fromOffset(196, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = gui,
	}, { corner(8), stroke(ink.edge, 1) })
	scaled(hud.kb)
	local kbLayout = list(0)
	kbLayout.Parent = hud.kb
	local head = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 33), LayoutOrder = 0, Parent = hud.kb })
	text(head, "Keybinds", { Weight = "SemiBold", Pos = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -14, 1, 0) })
	new("Frame", { BackgroundColor3 = ink.edge, BorderSizePixel = 0, Size = UDim2.new(1, -2, 0, 1), Position = UDim2.new(0, 1, 1, -1), Parent = head })
	hud.kbList = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1, Parent = hud.kb }, { list(0), padding(0, 4, 0, 6) })

	hud.wm = new("Frame", {
		Name = "Watermark", BackgroundColor3 = ink.card, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 16),
		Size = UDim2.fromOffset(0, 25), AutomaticSize = Enum.AutomaticSize.X, Parent = gui,
	}, { corner(5), stroke(ink.edge, 1), padding(10, 0, 10, 0), new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 9) }) })
	scaled(hud.wm)
	hud.fps = text(hud.wm, "60 fps", { TS = 12.5, Size = UDim2.new(0, 0, 1, 0), Auto = Enum.AutomaticSize.X })
	hud.fps.LayoutOrder = 1
	new("Frame", { BackgroundColor3 = ink.edge, BorderSizePixel = 0, Size = UDim2.fromOffset(1, 15), LayoutOrder = 2, Parent = hud.wm })
	hud.clock = text(hud.wm, "00:00", { Color = ink.label, TS = 12.5, Size = UDim2.new(0, 0, 1, 0), Auto = Enum.AutomaticSize.X })
	hud.clock.LayoutOrder = 3

	hud.toast = new("Frame", {
		Name = "Toast", BackgroundColor3 = C(24, 25, 29), AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -20, 1, -20),
		Size = UDim2.fromOffset(280, 54), Visible = false, Parent = gui,
	}, { corner(8), stroke(ink.edge, 1) })
	scaled(hud.toast)
	hud.toastTitle = text(hud.toast, "", { Pos = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -32, 0, 18) })
	hud.toastBody = text(hud.toast, "", { Color = ink.muted, TS = 12, Weight = "Regular", Pos = UDim2.fromOffset(16, 26),
		Size = UDim2.new(1, -32, 0, 18), Truncate = Enum.TextTruncate.AtEnd })
	local track = new("Frame", { BackgroundColor3 = ink.edge, BorderSizePixel = 0, Size = UDim2.new(1, -24, 0, 2),
		Position = UDim2.new(0, 12, 1, -5), Parent = hud.toast }, { corner(1) })
	hud.toastBar = new("Frame", { BackgroundColor3 = Library.Accent, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Parent = track }, { corner(1) })
	bindAccent(function(c) hud.toastBar.BackgroundColor3 = c end)

	local acc, frames, fps = 0, 0, 60
	connect(RunService.RenderStepped, function(dt)
		acc += dt
		frames += 1
		if acc >= 0.25 then
			fps = math.floor(frames / acc + 0.5)
			acc, frames = 0, 0
			hud.fps.Text = fps .. " fps"
			hud.clock.Text = os.date("%H:%M")
		end
		if hud.kb.Visible then
			for _, r in ipairs(self.KeybindRows) do
				local down = r.enabled and self.Flags[r.enabled] and self:IsDown(r.bind)
				local color = down and self.Accent or ink.muted
				r.name.TextColor3 = color
				r.key.TextColor3 = color
				local label = keyLabel(self.Flags[r.bind])
				if r.key.Text ~= label then r.key.Text = label end
			end
		end
	end)
end

function Library:Notify(title, detail)
	local hud = self._hud
	if not hud or self.Flags.ui_notifications == false then return end
	self._toastGen += 1
	local gen = self._toastGen
	hud.toastTitle.Text = title
	hud.toastBody.Text = detail or ""
	hud.toast.Position = UDim2.new(1, 40, 1, -20)
	hud.toast.Visible = true
	setProps(hud.toast, { Position = UDim2.new(1, -20, 1, -20) }, false, 0.18)
	hud.toastBar.Size = UDim2.fromScale(1, 1)
	TweenService:Create(hud.toastBar, TweenInfo.new(CONFIG.ToastSeconds, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(0, 1) }):Play()
	task.delay(CONFIG.ToastSeconds, function()
		if self.Alive and self._toastGen == gen then hud.toast.Visible = false end
	end)
end

---------------------------------------------------------------------------------------------------
-- Config files
---------------------------------------------------------------------------------------------------
local FS = {
	ok = typeof(writefile) == "function" and typeof(readfile) == "function" and typeof(isfile) == "function"
		and typeof(isfolder) == "function" and typeof(makefolder) == "function" and typeof(listfiles) == "function"
		and typeof(delfile) == "function",
}
local memoryConfigs = {}
local RESERVED = { CON = true, PRN = true, AUX = true, NUL = true }

local function safeName(name)
	if type(name) ~= "string" or name == "" or #name >= 80 then return false end
	if string.find(name, '[<>:"/\\|?*%c]') then return false end
	local last = string.sub(name, -1)
	if last == " " or last == "." then return false end
	local base = string.upper(string.match(name, "^[^%.]*") or "")
	base = string.gsub(base, "%s+$", "")
	if RESERVED[base] or string.match(base, "^COM%d$") or string.match(base, "^LPT%d$") then return false end
	return true
end

local function configDir()
	if not isfolder(CONFIG.Folder) then makefolder(CONFIG.Folder) end
	local dir = CONFIG.Folder .. "/configs"
	if not isfolder(dir) then makefolder(dir) end
	return dir
end

local function writeConfig(name, json)
	if FS.ok then writefile(configDir() .. "/" .. name .. ".json", json) else memoryConfigs[name] = json end
end
local function readConfig(name)
	if FS.ok then
		local path = configDir() .. "/" .. name .. ".json"
		if not isfile(path) then error("The selected config no longer exists.") end
		return readfile(path)
	end
	local j = memoryConfigs[name]
	if not j then error("The selected config no longer exists.") end
	return j
end
local function removeConfig(name)
	if FS.ok then delfile(configDir() .. "/" .. name .. ".json") else memoryConfigs[name] = nil end
end

function Library:ListConfigs()
	local names = {}
	if FS.ok then
		local ok, files = pcall(function() return listfiles(configDir()) end)
		if ok then
			for _, path in ipairs(files) do
				local n = string.match(path, "([^/\\]+)%.json$")
				if n and safeName(n) then table.insert(names, n) end
			end
		end
	else
		for n in pairs(memoryConfigs) do table.insert(names, n) end
	end
	table.sort(names)
	return names
end

function Library:RefreshConfigs()
	local names = self:ListConfigs()
	if self.SelectedConfig and not table.find(names, self.SelectedConfig) then self.SelectedConfig = nil end
	if self.ConfigListUI then self.ConfigListUI.SetItems(names) end
	if self._onSelect then self._onSelect() end
end

function Library:_selectConfig(name)
	self.SelectedConfig = name
	if self.NameBox then self.NameBox.Text = name end
	if self.ConfigListUI then self.ConfigListUI.Highlight(name) end
	if self._onSelect then self._onSelect() end
end

function Library:SetActiveConfig(name)
	self.ActiveConfig = name
	if self._profileLabel then self._profileLabel.Text = name end
end

function Library:SaveConfig(name)
	if not safeName(name) then
		self:Notify("Save failed", "Choose a valid file name (up to 79 characters).")
		return false
	end
	local flags = {}
	for _, el in ipairs(self.ElementOrder) do
		if el.Config then flags[el.Flag] = el:Serialize() end
	end
	local ok, err = pcall(function()
		writeConfig(name, HttpService:JSONEncode({ format = "menu", version = 1, flags = flags }))
	end)
	if not ok then self:Notify("Save failed", tostring(err)) return false end
	self:SetActiveConfig(name)
	self:RefreshConfigs()
	self:_selectConfig(name)
	self:Notify("Config saved", name)
	return true
end

function Library:LoadConfig(name)
	local function fail(msg) self:Notify("Load failed", msg) return false end
	if not safeName(name) then return fail("Invalid config name.") end
	local okRead, json = pcall(readConfig, name)
	if not okRead then return fail(tostring(json)) end
	local okDecode, data = pcall(function() return HttpService:JSONDecode(json) end)
	if not okDecode or type(data) ~= "table" or data.format ~= "menu" or data.version ~= 1 or type(data.flags) ~= "table" then
		return fail("The file is incomplete or uses an unknown format.")
	end
	local staged = {}
	for _, el in ipairs(self.ElementOrder) do
		if el.Config then
			local raw = data.flags[el.Flag]
			if raw ~= nil then
				local ok, value = el.Validate(raw)
				if not ok then return fail("Invalid value for " .. el.Flag .. ".") end
				staged[#staged + 1] = { el, value }
			end
		end
	end
	for _, s in ipairs(staged) do s[1]:Set(s[2]) end
	self:SetActiveConfig(name)
	self:Notify("Config loaded", name)
	return true
end

function Library:DeleteConfig(name)
	if not safeName(name) then return false end
	local ok, err = pcall(removeConfig, name)
	if not ok then self:Notify("Delete failed", tostring(err)) return false end
	if self.SelectedConfig == name then self.SelectedConfig = nil end
	if self.ActiveConfig == name then self:SetActiveConfig("default") end
	self:RefreshConfigs()
	self:Notify("Config deleted", name)
	return true
end

function Library:GetAutoload()
	if not FS.ok then return self._memAutoload end
	local ok, name = pcall(function()
		configDir()
		local p = CONFIG.Folder .. "/autoload.txt"
		return isfile(p) and readfile(p) or nil
	end)
	if ok and name and safeName(name) then return name end
	return nil
end

function Library:SetAutoload(name)
	if not FS.ok then self._memAutoload = name return true end
	local ok = pcall(function()
		configDir()
		local p = CONFIG.Folder .. "/autoload.txt"
		if name then writefile(p, name) elseif isfile(p) then delfile(p) end
	end)
	return ok
end

---------------------------------------------------------------------------------------------------
-- Built-in flags
---------------------------------------------------------------------------------------------------
Library._builtin.ui_accent = function(v) Library:SetAccent(v.Color) end
Library._builtin.ui_animations = function(v) Library.Animations = v end
Library._builtin.ui_scale = function(v) Library.Zoom = CONFIG.Zoom[v] or 1 Library:_applyScale() end
Library._builtin.ui_keybinds = function() Library:_updateHud() end
Library._builtin.ui_watermark = function() Library:_updateHud() end
Library._builtin.ui_effect = function(v) Library:_setEffect(v, Library.Flags.ui_effect_amount or 60) end
Library._builtin.ui_effect_amount = function(v) Library:_setEffect(Library.Flags.ui_effect or 2, v) end
Library._builtin.ui_dim = function() Library:_syncBackdrop() end
Library._builtin.ui_blur = function() Library:_syncBackdrop() end
Library._builtin.ui_menu_key = function(v)
	if Library._hideKey then Library._hideKey.Text = keyLabel(v) end
end

local function mount(gui)
	local ok = false
	if typeof(gethui) == "function" then ok = pcall(function() gui.Parent = gethui() end) end
	if not ok or not gui.Parent then ok = pcall(function() gui.Parent = game:GetService("CoreGui") end) end
	if not ok or not gui.Parent then gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui") end
end

---------------------------------------------------------------------------------------------------
-- Backdrop, minimize square, loader
---------------------------------------------------------------------------------------------------
function Library:_buildBackdrop(gui)
	local bd = new("Frame", {
		Name = "Backdrop", BackgroundColor3 = C(4, 5, 8), BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), ClipsDescendants = true, Visible = false, Parent = gui,
	})
	self._backdrop = bd
	local ok, blur = pcall(function()
		return new("BlurEffect", { Name = HttpService:GenerateGUID(false), Size = 0, Parent = Lighting })
	end)
	self._blur = ok and blur or nil

	local parts = {}
	for i = 1, IS_MOBILE and 45 or 80 do
		local f = new("Frame", { BackgroundColor3 = ink.white, BorderSizePixel = 0, Visible = false, Parent = bd })
		local c = new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = f })
		parts[i] = { f = f, c = c, x = math.random(), y = math.random(), z = math.random(), ph = math.random() * 6.283 }
	end
	self._parts, self._fxMode, self._fxCount, self._fxOn = parts, 2, 0, false

	local t = 0
	connect(RunService.RenderStepped, function(dt)
		local mode = self._fxMode
		if not self._fxOn or mode == 1 then return end
		dt = math.min(dt, 0.05)
		t += dt
		for i = 1, self._fxCount do
			local p = parts[i]
			if mode == 2 then
				p.y += dt * (0.04 + 0.06 * p.z)
				p.x += dt * (math.sin(t * 0.7 + p.ph) * 0.02 + 0.004)
			else
				p.y += dt * (0.85 + 0.6 * p.z)
				p.x -= dt * 0.1 * (0.6 + 0.4 * p.z)
			end
			if p.y > 1.05 then p.y = -0.05 p.x = math.random() end
			if p.x > 1.05 then p.x = -0.05 elseif p.x < -0.05 then p.x = 1.05 end
			p.f.Position = UDim2.fromScale(p.x, p.y)
		end
	end)
	self:_setEffect(2, 60)
end

function Library:_setEffect(mode, amount)
	if not self._parts then return end
	mode = mode or 2
	self._fxMode = mode
	local count = math.floor(#self._parts * math.clamp((amount or 60) / 100, 0, 1) + 0.5)
	self._fxCount = (mode == 1) and 0 or count
	for i, p in ipairs(self._parts) do
		local on = i <= self._fxCount
		p.f.Visible = on
		if on then
			if mode == 2 then
				local s = 2 + p.z * 3
				p.f.Size = UDim2.fromOffset(s, s)
				p.f.Rotation = 0
				p.f.BackgroundColor3 = ink.white
				p.f.BackgroundTransparency = 0.15 + (1 - p.z) * 0.5
				p.c.CornerRadius = UDim.new(0.5, 0)
			else
				p.f.Size = UDim2.fromOffset(1.5, 10 + p.z * 14)
				p.f.Rotation = 10
				p.f.BackgroundColor3 = C(170, 190, 230)
				p.f.BackgroundTransparency = 0.6 - p.z * 0.25
				p.c.CornerRadius = UDim.new(0, 0)
			end
		end
	end
end

function Library:_syncBackdrop()
	local bd = self._backdrop
	if not bd then return end
	local show = self.MenuVisible and not self.Minimized
	self._fxOn = show
	local dim = (self.Flags.ui_dim or 45) / 100
	if show then bd.Visible = true end
	setProps(bd, { BackgroundTransparency = show and (1 - dim) or 1 }, false, 0.25)
	if self._blur then
		local size = (show and self.Flags.ui_blur ~= false) and (IS_MOBILE and 10 or 16) or 0
		setProps(self._blur, { Size = size }, false, 0.3)
	end
	if not show then
		task.delay(0.3, function()
			if self.Alive and self._backdrop and not (self.MenuVisible and not self.Minimized) then
				self._backdrop.Visible = false
			end
		end)
	end
end

function Library:SetMinimized(state)
	if self.Minimized == state or not self.Window then return end
	self.Minimized = state
	self._minGen += 1
	local gen = self._minGen
	self:_closePopup()
	local frame, mini = self.Window.Frame, self._mini
	local us = frame.UIScale
	local d = self.Animations and 0.16 or 0
	if state then
		if d > 0 then tween(us, { Scale = self.Scale * 0.85 }, d) end
		mini.Frame.Visible = self.MenuVisible
		mini.Scale.Scale = d > 0 and 0.5 or 1
		if d > 0 then tween(mini.Scale, { Scale = 1 }, 0.25, Enum.EasingStyle.Back) end
		task.delay(d, function()
			if gen ~= self._minGen then return end
			frame.Visible = false
			us.Scale = self.Scale
		end)
	else
		mini.Frame.Visible = false
		frame.Visible = self.MenuVisible
		if d > 0 then
			us.Scale = self.Scale * 0.9
			tween(us, { Scale = self.Scale }, 0.2)
		end
	end
	self:_syncBackdrop()
end

function Library:_buildMini(gui)
	local S = 76
	local hit = new("TextButton", {
		Name = "Mini", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(S, S),
		Position = UDim2.fromOffset(IS_MOBILE and 48 or 18, 18), Visible = false, ZIndex = 4, Parent = gui,
	})
	local body = new("Frame", {
		BackgroundColor3 = C(8, 8, 10), BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Active = false, Parent = hit,
	}, { corner(22) })
	local ring = stroke(ink.edge, 1)
	ring.Parent = body
	local scale = new("UIScale", { Parent = body })
	local dot = new("Frame", {
		BackgroundColor3 = Library.Accent, BorderSizePixel = 0, Size = UDim2.fromOffset(6, 6),
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, -14), Parent = body,
	}, { corner(3) })
	bindAccent(function(c) dot.BackgroundColor3 = c end)
	text(body, "clarov", { Weight = "SemiBold", TS = 14, Align = Enum.TextXAlignment.Center, Pos = UDim2.fromOffset(0, 6) })
	self._mini = { Frame = hit, Scale = scale }

	connect(hit.MouseEnter, function() ring.Color = ink.muted end)
	connect(hit.MouseLeave, function() ring.Color = ink.edge end)

	local ms
	makeDrag(hit, function(pos)
		local cur = Vector2.new(pos.X, pos.Y)
		if not ms then ms = { p = cur, o = hit.AbsolutePosition, moved = false } return end
		local d = cur - ms.p
		if not ms.moved and d.Magnitude < 6 then return end
		ms.moved = true
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1920, 1080)
		local np = ms.o + d
		hit.Position = UDim2.fromOffset(math.clamp(np.X, 0, vp.X - S), math.clamp(np.Y, 0, vp.Y - S))
	end, function()
		local moved = ms and ms.moved
		ms = nil
		if not moved then self:SetMinimized(false) end
	end)
end

function Library:ShowLoader()
	local gui = new("ScreenGui", {
		Name = HttpService:GenerateGUID(false), ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 10001,
	})
	mount(gui)
	local overlay = new("Frame", { BackgroundColor3 = C(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1), Parent = gui })
	local group = new("CanvasGroup", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(300, 112),
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), GroupTransparency = 1, Parent = gui })
	local scale = new("UIScale", { Parent = group })
	local cam = workspace.CurrentCamera
	local base = cam and math.min(1, cam.ViewportSize.X / 340, cam.ViewportSize.Y / 160) or 1
	scale.Scale = base * 0.94

	local card = new("Frame", { BackgroundColor3 = ink.window, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Parent = group },
		{ corner(18), stroke(ink.edge, 1) })
	local dot = new("Frame", { BackgroundColor3 = Library.Accent, Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(24, 27),
		Parent = card }, { corner(4) })
	text(card, CONFIG.Title, { Weight = "SemiBold", TS = 17, Pos = UDim2.fromOffset(42, 18), Size = UDim2.new(1, -66, 0, 26) })
	local status = text(card, "Starting", { Color = ink.muted, TS = 12.5, Weight = "Regular", Pos = UDim2.fromOffset(24, 50),
		Size = UDim2.new(1, -96, 0, 18) })
	local pct = text(card, "0%", { Color = ink.label, TS = 12.5, Align = Enum.TextXAlignment.Right,
		Pos = UDim2.new(1, -24, 0, 50), Anchor = Vector2.new(1, 0), Size = UDim2.fromOffset(60, 18) })
	local track = new("Frame", { BackgroundColor3 = ink.raised, BorderSizePixel = 0, Size = UDim2.new(1, -48, 0, 4),
		Position = UDim2.fromOffset(24, 82), Parent = card }, { corner(2) })
	local fill = new("Frame", { BackgroundColor3 = Library.Accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), Parent = track },
		{ corner(2) })

	tween(group, { GroupTransparency = 0 }, 0.25)
	tween(scale, { Scale = base }, 0.3, Enum.EasingStyle.Back)
	tween(overlay, { BackgroundTransparency = 0.35 }, 0.3)

	local obj = { Gui = gui, target = 0, shown = 0 }
	local conn
	conn = connect(RunService.RenderStepped, function(dt)
		obj.shown += (obj.target - obj.shown) * math.min(1, dt * 9)
		if obj.target - obj.shown < 0.002 then obj.shown = obj.target end
		fill.Size = UDim2.fromScale(obj.shown, 1)
		pct.Text = string.format("%d%%", math.floor(obj.shown * 100 + 0.5))
		local pulse = 0.5 + 0.5 * math.sin(os.clock() * 4)
		dot.BackgroundTransparency = 0.45 * (1 - pulse)
	end)

	function obj:Step(p, msg, hold)
		self.target = math.clamp(p, 0, 1)
		if msg then status.Text = msg end
		task.wait(hold or 0.12)
	end
	function obj:Destroy()
		if conn then conn:Disconnect() conn = nil end
		if gui.Parent then gui:Destroy() end
	end
	function obj:Finish()
		self.target = 1
		status.Text = "Ready"
		local t0 = os.clock()
		while self.shown < 0.999 and os.clock() - t0 < 2 do task.wait() end
		task.wait(0.2)
		tween(group, { GroupTransparency = 1 }, 0.3)
		tween(scale, { Scale = base * 1.04 }, 0.3)
		tween(overlay, { BackgroundTransparency = 1 }, 0.3)
		task.wait(0.32)
		self:Destroy()
	end

	task.delay(25, function() if gui.Parent then obj:Destroy() end end)
	self._loader = obj
	return obj
end

function Library:CreateWindow(o)
	o = o or {}
	if o.Title then CONFIG.Title = tostring(o.Title) end
	if o.Folder then CONFIG.Folder = tostring(o.Folder) end
	local W, H, SW = CONFIG.WindowSize.X, CONFIG.WindowSize.Y, CONFIG.SidebarWidth
	local gui = new("ScreenGui", {
		Name = HttpService:GenerateGUID(false), ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 10000,
	})
	mount(gui)
	self.Gui = gui

	self:_buildBackdrop(gui)
	self:_buildHud(gui)

	local frame = new("Frame", {
		Name = "Window", BackgroundColor3 = ink.window, BorderSizePixel = 0, Size = UDim2.fromOffset(W, H),
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Active = true, ZIndex = 2, Parent = gui,
	}, { corner(18), stroke(ink.edge, 1), new("UIScale", { Name = "UIScale" }) })

	local sidebar = new("Frame", { BackgroundColor3 = ink.sidebar, BorderSizePixel = 0, Size = UDim2.new(0, SW, 1, 0), Parent = frame }, { corner(18) })
	new("Frame", { BackgroundColor3 = ink.sidebar, BorderSizePixel = 0, Size = UDim2.new(0, 20, 1, 0), Position = UDim2.new(1, -20, 0, 0), Parent = sidebar })
	new("Frame", { BackgroundColor3 = ink.edge, BorderSizePixel = 0, Size = UDim2.new(0, 1, 1, 0), Position = UDim2.new(1, -1, 0, 0), Parent = sidebar })

	local header = new("Frame", { Name = "Header", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 56), Active = true, Parent = sidebar })
	local hx = IS_MOBILE and 14 or 20
	local mark = new("Frame", { BackgroundColor3 = Library.Accent, Size = UDim2.fromOffset(8, 8), AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, hx, 0.5, 0), Parent = header }, { corner(4) })
	bindAccent(function(c) mark.BackgroundColor3 = c end)
	text(header, CONFIG.Title, { Weight = "SemiBold", TS = IS_MOBILE and 12.5 or 14.5,
		Pos = UDim2.fromOffset(hx + 16, 0), Size = UDim2.new(1, -(hx + 16 + 40), 1, 0), Truncate = Enum.TextTruncate.AtEnd })

	local minBtn = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = ink.raised, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(26, 26), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
		ZIndex = 3, Parent = header }, { corner(8) })
	local dash = new("Frame", { BackgroundColor3 = ink.muted, BorderSizePixel = 0, Size = UDim2.fromOffset(10, 2),
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 4, Parent = minBtn }, { corner(1) })
	connect(minBtn.MouseEnter, function() minBtn.BackgroundTransparency = 0 dash.BackgroundColor3 = ink.bright end)
	connect(minBtn.MouseLeave, function() minBtn.BackgroundTransparency = 1 dash.BackgroundColor3 = ink.muted end)
	connect(minBtn.MouseButton1Click, function() self:SetMinimized(true) end)

	local nav = new("Frame", { Name = "Nav", BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 64),
		Size = UDim2.new(1, -24, 0, 200), Parent = sidebar }, { list(4) })

	local footer = new("Frame", { Name = "Footer", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12), Size = UDim2.new(1, -24, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = sidebar }, { list(6) })
	local quick = new("Frame", { Name = "Quick", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1, Parent = footer }, { list(2) })
	new("Frame", { BackgroundColor3 = ink.edge, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), LayoutOrder = 2, Parent = footer })

	local window = setmetatable({ Frame = frame, Tabs = {}, Nav = nav, Quick = quick, Content = nil }, Window)
	self.Window = window
	self.WinSize = Vector2.new(W, H)
	self.MinSize = Vector2.new(SW + 380, 440)

	local profile = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 3, Parent = footer })
	self._profileLabel = text(profile, self.ActiveConfig, { Pos = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -40, 1, 0),
		TS = 12.5, Truncate = Enum.TextTruncate.AtEnd })
	local save = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(26, 26),
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Parent = profile })
	if Icons.save then
		new("ImageLabel", { BackgroundTransparency = 1, Image = Icons.save, ImageColor3 = ink.muted,
			Size = UDim2.fromOffset(15, 15), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = save })
	else
		text(save, "Save", { Color = ink.muted, TS = 11, Align = Enum.TextXAlignment.Center })
		save.Size = UDim2.fromOffset(34, 26)
	end
	connect(save.MouseButton1Click, function() self:SaveConfig(self.ActiveConfig) end)
	connect(profile.MouseButton1Click, function() window:SelectTabByName("Configs") end)

	local hide = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 4, Parent = footer }, {
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }), padding(8, 0, 0, 0) })
	local chip = new("Frame", { BackgroundColor3 = ink.raised, Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 1, Parent = hide }, { corner(5), padding(8, 0, 8, 0) })
	self._hideKey = text(chip, keyLabel("Insert"), { TS = 11, Size = UDim2.new(0, 0, 1, 0), Auto = Enum.AutomaticSize.X })
	local hideText = text(hide, "hide", { Color = ink.muted, TS = 12, Size = UDim2.new(0, 0, 1, 0), Auto = Enum.AutomaticSize.X })
	hideText.LayoutOrder = 2
	if IS_MOBILE then
		chip.Visible = false
		hideText.Text = "minimize"
	end
	connect(hide.MouseButton1Click, function()
		if IS_MOBILE then self:SetMinimized(true) else self:SetMenuVisible(false) end
	end)

	local content = new("Frame", { Name = "Content", BackgroundTransparency = 1, Position = UDim2.fromOffset(SW, 0),
		Size = UDim2.new(1, -SW, 1, 0), ClipsDescendants = true, Parent = frame })
	window.Content = content

	local layer = new("Frame", { Name = "PopupLayer", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = gui })
	self._popupLayer = layer
	self._blocker = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		ZIndex = 1, Visible = false, Parent = layer })
	connect(self._blocker.MouseButton1Click, function() self:_closePopup() end)

	local grip = new("TextButton", {
		Name = "ResizeGrip", Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(22, 22), AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -6, 1, -6),
		ZIndex = 20, Parent = frame,
	})
	local gripDots = {}
	for r = 0, 2 do
		for c = 0, 2 - r do
			table.insert(gripDots, new("Frame", {
				BackgroundColor3 = ink.faint, BorderSizePixel = 0, Size = UDim2.fromOffset(2, 2),
				Position = UDim2.fromOffset(15 - c * 5, 15 - r * 5), ZIndex = 21, Parent = grip,
			}, { corner(1) }))
		end
	end
	connect(grip.MouseEnter, function() for _, d in ipairs(gripDots) do d.BackgroundColor3 = ink.label end end)
	connect(grip.MouseLeave, function() for _, d in ipairs(gripDots) do d.BackgroundColor3 = ink.faint end end)
	local rs
	makeDrag(grip, function(pos)
		local mp = Vector2.new(pos.X, pos.Y)
		if not rs then rs = { p = mp, size = self.WinSize } return end
		self:_setWinSize(rs.size + (mp - rs.p) / math.max(self.Scale, 0.01))
	end, function() rs = nil self:_closePopup() end)

	local dragging, dragStart, startPos = false, nil, nil
	connect(header.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, frame.Position
		end
	end)
	connect(UIS.InputChanged, function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			local ox, oy = startPos.X.Offset + d.X, startPos.Y.Offset + d.Y
			local cam = workspace.CurrentCamera
			if cam then
				local vp, hs = cam.ViewportSize, frame.AbsoluteSize / 2
				local loX, hiX = hs.X - startPos.X.Scale * vp.X, vp.X - hs.X - startPos.X.Scale * vp.X
				local loY, hiY = hs.Y - startPos.Y.Scale * vp.Y, vp.Y - hs.Y - startPos.Y.Scale * vp.Y
				ox = math.max(loX, math.min(hiX, ox))
				oy = math.max(loY, math.min(hiY, oy))
			end
			frame.Position = UDim2.new(startPos.X.Scale, ox, startPos.Y.Scale, oy)
		end
	end)
	connect(UIS.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
	end)

	local function watchCamera()
		local cam = workspace.CurrentCamera
		if cam then connect(cam:GetPropertyChangedSignal("ViewportSize"), function() self:_applyScale() end) end
		self:_applyScale()
	end
	connect(workspace:GetPropertyChangedSignal("CurrentCamera"), watchCamera)
	watchCamera()

	connect(UIS.InputBegan, function(input)
		if not self.Loaded or self.Binding or UIS:GetFocusedTextBox() then return end
		if self:Matches(input, "ui_panic_key") then
			self:Panic()
		elseif self:Matches(input, "ui_menu_key") then
			if self.Minimized and self.MenuVisible then self:SetMinimized(false)
			else self:SetMenuVisible(not self.MenuVisible) end
		end
	end)

	self:_buildMini(gui)

	self.MenuVisible = false
	frame.Visible = false
	return window
end

function Library:Panic()
	for _, el in ipairs(self.ElementOrder) do
		if el.PanicValue ~= nil then el:Set(el.PanicValue) end
	end
	for _, fn in ipairs(self.PanicCallbacks) do task.spawn(fn) end
	self:SetMenuVisible(false)
end

function Library:OnPanic(fn) table.insert(self.PanicCallbacks, fn) end
function Library:OnUnload(fn) table.insert(self.UnloadCallbacks, fn) end

function Library:Ready()
	self:RefreshConfigs()
	local auto = self:GetAutoload()
	if auto and table.find(self:ListConfigs(), auto) then
		self:LoadConfig(auto)
	else
		self:Notify(CONFIG.Title, "Press " .. keyLabel(self.Flags.ui_menu_key or "Insert") .. " to toggle the menu")
	end
	if not FS.ok then
		self:Notify("No file API", "This executor has no file functions; configs live in memory only.")
	end
end

function Library:Unload()
	if not self.Alive then return end
	pcall(function()
		for _, el in ipairs(self.ElementOrder) do
			if el.PanicValue ~= nil then el:Set(el.PanicValue) end
		end
		for _, fn in ipairs(self.PanicCallbacks) do pcall(fn) end
	end)
	for _, fn in ipairs(self.UnloadCallbacks) do pcall(fn) end
	self.Alive = false
	for _, c in ipairs(self.Connections) do pcall(function() c:Disconnect() end) end
	table.clear(self.Connections)
	if self._blur then pcall(function() self._blur:Destroy() end) end
	if self._loader then self._loader:Destroy() end
	if self.Gui then self.Gui:Destroy() end
	if genv.__MenuLib == self then genv.__MenuLib = nil end
end
---------------------------------------------------------------------------------------------------
-- Dropdown / Multi Refresh Patch (paste before `return Library` at the end of Main.lua)
---------------------------------------------------------------------------------------------------
do
	local function setChoicePreviewText(el, newItems, value, multi)
		local row = el and el.Row
		if not row then return end
		local textValue
		if not multi then
			textValue = (newItems and newItems[value]) or "None"
		else
			local parts = {}
			for i, name in ipairs(newItems or {}) do
				if bit32.band(value, bit32.lshift(1, i - 1)) ~= 0 then
					table.insert(parts, name)
				end
			end
			textValue = #parts > 0 and table.concat(parts, ", ") or "None"
		end
		for _, desc in ipairs(row:GetDescendants()) do
			if desc:IsA("TextButton") and desc.Size.X.Offset >= 100 then
				local lbl = desc:FindFirstChildOfClass("TextLabel")
				if lbl then
					lbl.Text = textValue
					break
				end
			end
		end
	end

	local oldChoiceRow = Container.AddDropdown
	local oldMultiRow = Container.AddMulti

	local function patchChoiceMethod(methodName, isMulti)
		local orig = Container[methodName]
		if type(orig) ~= "function" then return end

		Container[methodName] = function(self, flag, o)
			local opts = o or {}
			local el = orig(self, flag, opts)

			function el:Refresh(newItems, keepSelection)
				assert(type(newItems) == "table", "Dropdown Refresh requires a table of items")
				local count = #newItems
				local prevItems = self.Items or {}
				local curVal = Library.Flags[self.Flag]
				local nextVal

				if not isMulti then
					nextVal = (count > 0) and 1 or 0
					if keepSelection and type(curVal) == "number" and prevItems[curVal] then
						local prevName = prevItems[curVal]
						for i, name in ipairs(newItems) do
							if name == prevName then
								nextVal = i
								break
							end
						end
					end
					self.Normalize = function(v)
						if type(v) ~= "number" or v % 1 ~= 0 then return false end
						if count == 0 then return v == 0, 0 end
						if v < 1 or v > count then return false end
						return true, v
					end
					self.Validate = self.Normalize
				else
					nextVal = 0
					if keepSelection and type(curVal) == "number" and curVal > 0 then
						for oldIdx, name in ipairs(prevItems) do
							if bit32.band(curVal, bit32.lshift(1, oldIdx - 1)) ~= 0 then
								for newIdx, newName in ipairs(newItems) do
									if newName == name then
										nextVal = bit32.bor(nextVal, bit32.lshift(1, newIdx - 1))
									end
								end
							end
						end
					end
					local maxMask = 2 ^ count
					self.Normalize = function(v)
						if type(v) ~= "number" or v % 1 ~= 0 then return false end
						if v < 0 or v >= maxMask then return false end
						return true, v
					end
					self.Validate = self.Normalize
				end

				self.Items = newItems
				Library.Flags[self.Flag] = nextVal
				setChoicePreviewText(self, newItems, nextVal, isMulti)

				for _, fn in ipairs(self.Callbacks) do
					task.spawn(fn, nextVal)
				end
				Library:_changed(self.Flag)
				return nextVal
			end

			return el
		end
	end

	patchChoiceMethod("AddDropdown", false)
	patchChoiceMethod("AddMulti", true)
end

genv.__MenuLib = Library
return Library
