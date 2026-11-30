-- OblivionUI: an executor-loaded Roblox client UI library.
-- The UI is parented to gethui() when available, then CoreGui, then PlayerGui.
-- The library supplies interface controls; callbacks remain caller-owned.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LUCIDE_SOURCE_URL = "https://raw.githubusercontent.com/deividcomsono/lucide-roblox-direct/refs/heads/main/source.lua"
local function loadLucideProvider()
	local compiler = loadstring
	if type(compiler) ~= "function" and type(getgenv) == "function" then
		local ok, environment = pcall(getgenv)
		if ok and type(environment) == "table" then compiler = environment.loadstring end
	end
	if type(compiler) ~= "function" then
		return nil, "executor loadstring is unavailable"
	end
	local httpOk, source = pcall(function() return game:HttpGet(LUCIDE_SOURCE_URL) end)
	if not httpOk or type(source) ~= "string" or source == "" then
		return nil, "could not download Lucide source: " .. tostring(source)
	end
	local compileOk, chunk = pcall(compiler, source)
	if not compileOk or type(chunk) ~= "function" then
		return nil, "could not compile Lucide source: " .. tostring(chunk)
	end
	local runOk, provider = pcall(chunk)
	if not runOk or type(provider) ~= "table" then
		return nil, "Lucide source did not return an icon provider: " .. tostring(provider)
	end
	return provider
end

local DEFAULT_ICON_PROVIDER, LUCIDE_LOAD_ERROR = loadLucideProvider()
if LUCIDE_LOAD_ERROR then
	warn("[OblivionUI] Lucide icons unavailable: " .. LUCIDE_LOAD_ERROR)
end

local Library = {}
Library.__index = Library
Library.LucideSource = LUCIDE_SOURCE_URL
Library.LucideLoadError = LUCIDE_LOAD_ERROR

local DEFAULT_THEME = {
	Background = Color3.fromRGB(11, 12, 14),
	Surface = Color3.fromRGB(16, 17, 20),
	Surface2 = Color3.fromRGB(21, 23, 26),
	Surface3 = Color3.fromRGB(33, 36, 41),
	Stroke = Color3.fromRGB(34, 37, 42),
	StrokeHover = Color3.fromRGB(58, 63, 70),
	Text = Color3.fromRGB(236, 238, 241),
	Muted = Color3.fromRGB(138, 144, 153),
	Accent = Color3.fromRGB(235, 64, 72),
	AccentDark = Color3.fromRGB(54, 12, 16),
	Success = Color3.fromRGB(95, 211, 141),
	Error = Color3.fromRGB(255, 107, 107),
}

local function makeTheme(accent: Color3, accentDark: Color3)
	local theme = table.clone(DEFAULT_THEME)
	theme.Accent, theme.AccentDark = accent, accentDark
	return theme
end

Library.Themes = {
	Default = DEFAULT_THEME,
	Crimson = makeTheme(Color3.fromRGB(235, 64, 72), Color3.fromRGB(30, 6, 8)),
	Midnight = makeTheme(Color3.fromRGB(107, 184, 255), Color3.fromRGB(6, 18, 32)),
	Ember = makeTheme(Color3.fromRGB(255, 178, 26), Color3.fromRGB(30, 18, 0)),
	Rose = makeTheme(Color3.fromRGB(255, 120, 150), Color3.fromRGB(32, 8, 14)),
	Mono = makeTheme(Color3.fromRGB(232, 234, 233), Color3.fromRGB(14, 15, 15)),
}

local FONT = Enum.Font.BuilderSans
local function create(className: string, props: {[string]: any}?, parent: Instance?): Instance
	local object = Instance.new(className)
	for key, value in pairs(props or {}) do
		(object :: any)[key] = value
	end
	if parent then object.Parent = parent end
	return object
end

local function corner(parent: Instance, radius: number?)
	return create("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end

local function outline(parent: Instance, color: Color3, transparency: number?)
	return create("UIStroke", { Color = color, Transparency = transparency or 0, Thickness = 1 }, parent)
end

local function label(parent: Instance, text: string, size: number, color: Color3, props: {[string]: any}?)
	local p = props or {}
	p.Text = text
	p.Font = p.Font or FONT
	p.TextSize = size
	p.TextColor3 = color
	p.BackgroundTransparency = 1
	p.TextXAlignment = p.TextXAlignment or Enum.TextXAlignment.Left
	p.TextYAlignment = p.TextYAlignment or Enum.TextYAlignment.Center
	p.TextTruncate = Enum.TextTruncate.AtEnd
	return create("TextLabel", p, parent) :: TextLabel
end

local function button(parent: Instance, text: string, theme, size: UDim2?)
	local b = create("TextButton", {
		AutoButtonColor = false, Text = text, Font = FONT, TextSize = 13,
		TextColor3 = theme.Text, BackgroundColor3 = theme.Surface2,
		Size = size or UDim2.new(1, 0, 0, 36),
	}, parent) :: TextButton
	corner(b, 9); outline(b, theme.Stroke)
	b.MouseEnter:Connect(function() TweenService:Create(b, TweenInfo.new(.12), {BackgroundColor3 = theme.Surface3}):Play() end)
	b.MouseLeave:Connect(function() TweenService:Create(b, TweenInfo.new(.12), {BackgroundColor3 = theme.Surface2}):Play() end)
	return b
end

local function makeList(parent: Instance, padding: number?)
	local layout = create("UIListLayout", {
		Padding = UDim.new(0, padding or 8), SortOrder = Enum.SortOrder.LayoutOrder,
	}, parent) :: UIListLayout
	local function fit()
		if parent:IsA("ScrollingFrame") then parent.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 8) end
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	fit()
	return layout
end

local function safeCallback(callback, ...)
	if type(callback) ~= "function" then return end
	local ok, err = pcall(callback, ...)
	if not ok then warn("[OblivionUI] callback failed: " .. tostring(err)) end
end

local function resolveGuiParent(player: Player, preferred: Instance?)
	if preferred and typeof(preferred) == "Instance" then return preferred end
	if type(gethui) == "function" then
		local ok, hiddenGui = pcall(gethui)
		if ok and typeof(hiddenGui) == "Instance" then return hiddenGui end
	end
	local ok, coreGui = pcall(function() return game:GetService("CoreGui") end)
	if ok and coreGui then return coreGui end
	return player:WaitForChild("PlayerGui")
end

local function resolveIcon(provider, icon)
	if icon == nil then return nil end
	local value = icon
	if type(icon) == "number" then
		value = "rbxassetid://" .. tostring(icon)
	elseif type(icon) == "string" and not icon:match("^rbxasset") and not icon:match("^rbxthumb") and not icon:match("^https?://") then
		value = nil
		if provider then
			local function try(fn, ...)
				if type(fn) ~= "function" then return nil end
				local ok, result = pcall(fn, ...)
				if ok and result ~= nil then return result end
			end
			-- Lucide Roblox Direct exposes GetAsset as a static function and returns
			-- Url plus sprite-sheet rect metadata. Other providers can use method APIs.
			value = try(provider.GetAsset, icon)
				or try(provider.GetAsset, provider, icon)
				or try(provider.GetIcon, provider, icon)
				or try(provider.GetIcon, icon)
				or try(provider.getIcon, icon)
				or (provider.Icons and provider.Icons[icon])
				or provider[icon]
		end
	end
	if type(value) == "number" then value = "rbxassetid://" .. tostring(value) end
	if type(value) == "string" then
		if value:match("^%d+$") then value = "rbxassetid://" .. value end
		return {Image = value}
	end
	if type(value) ~= "table" then return nil end
	local image = value.Url or value.Image or value.Icon or value.AssetId or value.ImageId
	if type(image) == "number" then image = "rbxassetid://" .. tostring(image) end
	if type(image) == "string" and image:match("^%d+$") then image = "rbxassetid://" .. image end
	if type(image) ~= "string" then image = nil end
	return {
		Image = image,
		ImageRectSize = typeof(value.ImageRectSize) == "Vector2" and value.ImageRectSize or nil,
		ImageRectOffset = typeof(value.ImageRectOffset) == "Vector2" and value.ImageRectOffset or nil,
		FontFace = value.FontFace,
		Text = value.Text,
	}
end

local function createIcon(parent: Instance, provider, name, props: {[string]: any}?)
	local resolved = resolveIcon(provider, name)
	if not resolved then return nil end
	props = props or {}
	if resolved.Image then
		-- Build an ImageLabel from image-safe fields only. The old helper received both
		-- image and text props, and assigning a TextColor3 field to an ImageLabel raised
		-- from the generic create() property loop during AddTab.
		return create("ImageLabel", {
			Name = props.Name or "Icon",
			Image = resolved.Image,
			ImageColor3 = props.ImageColor3,
			ImageTransparency = props.ImageTransparency,
			ImageRectSize = resolved.ImageRectSize or Vector2.zero,
			ImageRectOffset = resolved.ImageRectOffset or Vector2.zero,
			ScaleType = props.ScaleType,
			BackgroundTransparency = props.BackgroundTransparency,
			AnchorPoint = props.AnchorPoint,
			Position = props.Position,
			Size = props.Size,
			LayoutOrder = props.LayoutOrder,
			ZIndex = props.ZIndex,
		}, parent)
	end
	if resolved.Text then
		return create("TextLabel", {
			Name = props.Name or "Icon",
			Text = resolved.Text,
			TextColor3 = props.TextColor3 or props.ImageColor3,
			TextSize = props.TextSize,
			FontFace = resolved.FontFace,
			BackgroundTransparency = 1,
			AnchorPoint = props.AnchorPoint,
			Position = props.Position,
			Size = props.Size,
			LayoutOrder = props.LayoutOrder,
			ZIndex = props.ZIndex,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Center,
		}, parent)
	end
	return nil
end

local function controlObject(default, callback)
	local control = { Value = default, Callback = callback, _listeners = {} }
	function control:SetValue(value)
		self.Value = value
		if self._render then self:_render() end
		safeCallback(self.Callback, value)
		for _, listener in ipairs(self._listeners) do safeCallback(listener, value) end
	end
	function control:OnChanged(fn)
		table.insert(self._listeners, fn)
		safeCallback(fn, self.Value)
		return self
	end
	function control:SetDisabled(disabled: boolean)
		self.Disabled = disabled
		if self._setDisabled then self:_setDisabled(disabled) end
		return self
	end
	return control
end

local Window = {}; Window.__index = Window
local Tab = {}; Tab.__index = Tab
local Groupbox = {}; Groupbox.__index = Groupbox

function Library.new(options: {[string]: any}?)
	options = options or {}
	local self = setmetatable({}, Library)
	local selectedTheme = type(options.Theme) == "table" and options.Theme or Library.Themes[options.Theme or "Default"] or DEFAULT_THEME
	self.ThemeName = type(options.Theme) == "string" and options.Theme or "Custom"
	self.Theme = table.clone(DEFAULT_THEME)
	for k, v in pairs(selectedTheme) do self.Theme[k] = v end
	self.Player = options.Player or Players.LocalPlayer
	assert(self.Player, "OblivionUI.new must be called from a client")
	self.GuiParent = resolveGuiParent(self.Player, options.GuiParent)
	self.Gui = create("ScreenGui", {
		Name = options.Name or "OblivionUI", ResetOnSpawn = false,
		IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, self.GuiParent) :: ScreenGui
	self.Windows = {}
	self._connections = {}
	self.Options = {}
	self.Toggles = {}
	self.Keybinds = {}
	self.KeybindMode = "All"
	self._keybindRefreshers = {}
	self.IconModule = options.IconModule or DEFAULT_ICON_PROVIDER
	self._unloadCallbacks = {}
	return self
end

function Library:SetIconModule(module)
	self.IconModule = module
	return self
end

function Library:GetIcon(name: string)
	return resolveIcon(self.IconModule, name)
end

function Library:PreloadIcons(names: {string}?)
	local loaded = {}
	for _, name in ipairs(names or {}) do
		local icon = self:GetIcon(name)
		if icon then loaded[name] = icon end
	end
	return loaded
end

function Library:CreateWindow(options: any, autoShow: boolean?)
	if type(options) == "string" then options = {Title = options, AutoShow = autoShow} end
	options = options or {}
	local theme = self.Theme
	local window = setmetatable({ Library = self, Tabs = {}, Title = options.Title or "Oblivion", _connections = {} }, Window)
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local requestedSize = typeof(options.Size) == "UDim2" and options.Size or UDim2.fromOffset(options.Width or 780, options.Height or 620)
	local requestedWidth = requestedSize.X.Offset > 0 and requestedSize.X.Offset or viewport.X * requestedSize.X.Scale
	local requestedHeight = requestedSize.Y.Offset > 0 and requestedSize.Y.Offset or viewport.Y * requestedSize.Y.Scale
	local width = math.clamp(requestedWidth, 480, math.max(480, viewport.X - 24))
	local height = math.clamp(requestedHeight, 360, math.max(360, viewport.Y - 32))
	local initialPosition = typeof(options.Position) == "UDim2" and options.Position or UDim2.fromScale(.5, .5)
	local root = create("Frame", {
		Name = "Window", AnchorPoint = Vector2.new(.5, .5), Position = initialPosition,
		Size = UDim2.fromOffset(width, height), BackgroundColor3 = theme.Background,
		Visible = options.AutoShow ~= false,
	}, self.Gui) :: Frame
	local scale = create("UIScale", {Scale = math.min(1, viewport.X / width, viewport.Y / height)}, root)
	corner(root, 16); outline(root, theme.Stroke)
	create("UIGradient", { Color = ColorSequence.new(theme.Background, theme.AccentDark), Rotation = 25, Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, .08), NumberSequenceKeypoint.new(1, .68)}) }, root)
	window.Root = root
	local sidebar = create("Frame", { Name = "Sidebar", Position = UDim2.fromOffset(10, 10), Size = UDim2.new(0, 220, 1, -20), BackgroundColor3 = theme.Surface, }, root) :: Frame
	corner(sidebar, 13); outline(sidebar, theme.Stroke)
	local brand = create("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(18, 16), Size = UDim2.new(1, -36, 0, 46) }, sidebar)
	local logoTile = create("Frame", { BackgroundColor3 = theme.Surface3, Size = UDim2.fromOffset(40, 40) }, brand); corner(logoTile, 11)
	local logo = createIcon(logoTile, self.IconModule, options.Logo, {BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, AnchorPoint = Vector2.new(.5,.5), Position = UDim2.fromScale(.5,.5), Size = UDim2.fromOffset(24,24)})
	if logo then
		if logo:IsA("ImageLabel") then logo.ImageColor3 = theme.Text end
	else
		label(logoTile, options.LogoText or "◉", 22, theme.Text, {Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center})
	end
	label(brand, options.Title or "Oblivion", 18, theme.Text, {Position = UDim2.fromOffset(52, 2), Size = UDim2.new(1, -52, 0, 22), Font = Enum.Font.BuilderSansBold})
	label(brand, options.Subtitle or "Universal", 12, theme.Muted, {Position = UDim2.fromOffset(52, 24), Size = UDim2.new(1, -52, 0, 17)})
	local search = create("TextBox", { Name = "Search", ClearTextOnFocus = false, PlaceholderText = "⌕   Search controls", Text = "", Font = FONT, TextSize = 13, TextColor3 = theme.Text, PlaceholderColor3 = theme.Muted, BackgroundColor3 = theme.Surface2, Position = UDim2.fromOffset(12, 74), Size = UDim2.new(1, -24, 0, 42), }, sidebar) :: TextBox
	corner(search, 10); outline(search, theme.Stroke)
	local nav = create("ScrollingFrame", { Name = "Navigation", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(12, 128), Size = UDim2.new(1, -24, 1, -176), CanvasSize = UDim2.new(), ScrollBarThickness = 3, ScrollBarImageColor3 = theme.StrokeHover }, sidebar) :: ScrollingFrame
	makeList(nav, 5)
	local hint = label(sidebar, "RightShift  to hide", 12, theme.Muted, {Position = UDim2.new(0, 16, 1, -30), Size = UDim2.new(1, -32, 0, 18)})
	local main = create("Frame", { Name = "Content", BackgroundTransparency = 1, Position = UDim2.new(0, 242, 0, 10), Size = UDim2.new(1, -252, 1, -20) }, root) :: Frame
	window.Main = main; window.Sidebar = sidebar; window.Navigation = nav; window.Search = search
	local header = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -44, 0, 42) }, main)
	window.PageTitle = label(header, "Home", 22, theme.Text, {Size = UDim2.fromScale(1, 1), Font = Enum.Font.BuilderSansBold})
	local close = create("TextButton", { Text = "×", Font = FONT, TextSize = 24, TextColor3 = theme.Muted, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(36, 36) }, main) :: TextButton
	close.Activated:Connect(function() window:Destroy() end)
	local pageHolder = create("Frame", { Name = "Pages", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 1, -50) }, main) :: Frame
	window.Pages = pageHolder
	window.Footer = label(sidebar, options.Footer or "", 11, theme.Muted, {
		Position = UDim2.new(0, 16, 1, -52), Size = UDim2.new(1, -32, 0, 14),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	local dragging, dragInput, dragStart, startPos = false, nil, nil, nil
	header.Active = true
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true; dragStart = input.Position; startPos = root.Position
			input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
		end
	end)
	header.InputChanged:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then dragInput = input end end)
	table.insert(window._connections, UserInputService.InputChanged:Connect(function(input)
		if dragging and input == dragInput and dragStart and startPos then
			local delta = input.Position - dragStart
			root.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
			if window.Snapping then
				local current = root.AbsolutePosition
				local currentSize = root.AbsoluteSize
				local margin, distance = window.SnapMargin or 8, window.SnapDistance or 18
				local x = current.X + currentSize.X / 2
				local y = current.Y + currentSize.Y / 2
				if math.abs(current.X - margin) <= distance then x = margin + currentSize.X / 2
				elseif math.abs(current.X + currentSize.X - (viewport.X - margin)) <= distance then x = viewport.X - margin - currentSize.X / 2
				elseif math.abs(current.X + currentSize.X / 2 - viewport.X / 2) <= distance then x = viewport.X / 2 end
				if math.abs(current.Y - margin) <= distance then y = margin + currentSize.Y / 2
				elseif math.abs(current.Y + currentSize.Y - (viewport.Y - margin)) <= distance then y = viewport.Y - margin - currentSize.Y / 2
				elseif math.abs(current.Y + currentSize.Y / 2 - viewport.Y / 2) <= distance then y = viewport.Y / 2 end
				root.Position = UDim2.fromOffset(x, y)
			end
		end
	end))
	local toggleKey = options.ToggleKey or options.ToggleKeybind or Enum.KeyCode.RightShift
	hint.Text = toggleKey.Name .. "  to hide"
	table.insert(window._connections, UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == toggleKey then root.Visible = not root.Visible end
	end))
	if options.ShowMobileButtons or UserInputService.TouchEnabled then
		local mobileSide = options.MobileButtonsSide == "Left" and 0 or 1
		local mobileButton = button(self.Gui, "☰", theme, UDim2.fromOffset(48, 48))
		mobileButton.AnchorPoint = Vector2.new(mobileSide, 1)
		mobileButton.Position = UDim2.new(mobileSide, mobileSide == 0 and 14 or -14, 1, -18)
		mobileButton.TextSize = 20
		mobileButton.ZIndex = 80
		mobileButton.Activated:Connect(function() window:Toggle() end)
		window.MobileButton = mobileButton
	end
	local function updateScale()
		local camera = workspace.CurrentCamera
		if camera then scale.Scale = math.min(1, camera.ViewportSize.X / math.max(root.Size.X.Offset, 1), camera.ViewportSize.Y / math.max(root.Size.Y.Offset, 1)) end
	end
	if workspace.CurrentCamera then table.insert(window._connections, workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)) end
	search:GetPropertyChangedSignal("Text"):Connect(function() window:_filter(search.Text) end)
	window.UIScale = scale
	if options.Resizable then
		local handle = create("TextButton", {Text = "↘", Font = FONT, TextSize = 13, TextColor3 = theme.Muted, BackgroundColor3 = theme.Surface2, AnchorPoint = Vector2.new(1,1), Position = UDim2.fromScale(1,1), Size = UDim2.fromOffset(28,28)}, root) :: TextButton
		corner(handle, 8)
		local resizing, resizeStart, sizeStart = false, nil, nil
		handle.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then resizing = true; resizeStart = input.Position; sizeStart = root.AbsoluteSize end
		end)
		table.insert(window._connections, UserInputService.InputChanged:Connect(function(input)
			if resizing and resizeStart and sizeStart and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				local delta = input.Position - resizeStart
				root.Size = UDim2.fromOffset(math.clamp(sizeStart.X + delta.X, 480, math.max(480, viewport.X - 24)), math.clamp(sizeStart.Y + delta.Y, 360, math.max(360, viewport.Y - 32)))
			end
		end))
		table.insert(window._connections, UserInputService.InputEnded:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then resizing = false end end))
	end
	table.insert(self.Windows, window)
	return window
end

function Window:_filter(query: string)
	query = string.lower(query)
	for _, tab in ipairs(self.Tabs) do
		for _, group in ipairs(tab.Groupboxes) do
			for _, item in ipairs(group.Items) do
				if item.Instance and item.Instance.Parent then
					item.Instance.Visible = query == "" or string.find(string.lower(item.SearchText or ""), query, 1, true) ~= nil
				end
			end
		end
	end
end

function Window:SetWindowTitle(title: string)
	self.Title = title
	self.PageTitle.Text = title
end

Window.ChangeTitle = Window.SetWindowTitle

function Window:SetFooter(text: string)
	self.Footer.Text = text or ""
end

function Window:ShowTabInfo(name: string, description: string?)
	self.PageTitle.Text = name .. (description and ("   ·   " .. description) or "")
end

function Window:HideTabInfo()
	self.PageTitle.Text = self.Title
end

function Window:Toggle(visible: boolean?)
	self.Root.Visible = if visible == nil then not self.Root.Visible else visible
	return self.Root.Visible
end

function Window:SetBackgroundImage(asset: string?)
	local existing = self.Root:FindFirstChild("BackgroundImage")
	if existing then existing:Destroy() end
	if asset then
		local image = create("ImageLabel", {Name = "BackgroundImage", BackgroundTransparency = 1, Image = tostring(asset), ImageTransparency = .82, ScaleType = Enum.ScaleType.Crop, Size = UDim2.fromScale(1,1), ZIndex = 0}, self.Root)
		corner(image, 16)
	end
end

function Window:SetCornerRadius(radius: number)
	local c = self.Root:FindFirstChildOfClass("UICorner")
	if c then c.CornerRadius = UDim.new(0, math.max(0, radius)) end
end

function Window:SetAlwaysOnTop(enabled: boolean)
	self.Library.Gui.DisplayOrder = enabled and 100 or 10
end

function Window:SetSnapping(enabled: boolean, distance: number?, margin: number?)
	self.Snapping = enabled
	self.SnapDistance = distance or 18
	self.SnapMargin = margin or 8
end

function Window:AddTab(name: any, iconName: string?, description: string?, order: number?)
	local theme = self.Library.Theme
	local config = if type(name) == "table" then name else {Name = name, Icon = iconName, Description = description, Order = order}
	name = config.Name or "Tab"
	iconName = config.Icon or config.IconName
	local tab = setmetatable({ Window = self, Name = name, Description = config.Description, Tooltip = config.Tooltip, IconName = config.Icon or config.IconName, Groupboxes = {}, SubTabs = {}, }, Tab)
	local navButton = button(self.Navigation, name, theme, UDim2.new(1, 0, 0, 42))
	navButton.LayoutOrder = config.Order or (#self.Tabs + 1)
	navButton.TextXAlignment = Enum.TextXAlignment.Left
	local padding = create("UIPadding", {PaddingLeft = UDim.new(0, iconName and 38 or 12), PaddingRight = UDim.new(0, 8)}, navButton)
	local tabIcon = createIcon(navButton, self.Library.IconModule, iconName, {Name = "Icon", BackgroundTransparency = 1, ImageColor3 = theme.Muted, TextColor3 = theme.Muted, TextSize = 16, ScaleType = Enum.ScaleType.Fit, Position = UDim2.fromOffset(12, 13), Size = UDim2.fromOffset(16,16)})
	local page = create("ScrollingFrame", { Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), CanvasSize = UDim2.new(), ScrollBarThickness = 4, ScrollBarImageColor3 = theme.StrokeHover }, self.Pages) :: ScrollingFrame
	local columns = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, page)
	local left = create("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 0), Size = UDim2.new(.5, -7, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, columns)
	local right = create("Frame", {BackgroundTransparency = 1, Position = UDim2.new(.5, 7, 0, 0), Size = UDim2.new(.5, -7, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, columns)
	makeList(left, 12); makeList(right, 12)
	local function updateCanvas()
		page.CanvasSize = UDim2.fromOffset(0, math.max(left.AbsoluteSize.Y, right.AbsoluteSize.Y) + 12)
	end
	left:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateCanvas); right:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateCanvas)
	tab.Page, tab.Left, tab.Right, tab.Button, tab.Columns = page, left, right, navButton, columns
	function tab:Show()
		for _, other in ipairs(self.Window.Tabs) do other.Page.Visible = false; other.Button.BackgroundColor3 = theme.Surface2 end
		page.Visible = true; navButton.BackgroundColor3 = theme.AccentDark
		self.Window:ShowTabInfo(self.Name, self.Description)
	end
	tab.ShowTab = tab.Show
	function tab:Hide()
		page.Visible = false
		navButton.BackgroundColor3 = theme.Surface2
	end
	tab.HideTab = tab.Hide
	function tab:SetVisible(visible: boolean)
		navButton.Visible = visible
		if not visible and page.Visible then
			for _, other in ipairs(self.Window.Tabs) do
				if other ~= self and other.Button.Visible then other:Show(); break end
			end
		end
	end
	function tab:SetOrder(newOrder: number)
		navButton.LayoutOrder = newOrder
	end
	tab.SetLayoutOrder = tab.SetOrder
	function tab:SetName(newName: string)
		self.Name = newName
		navButton.Text = newName
		if page.Visible then self.Window.PageTitle.Text = newName end
	end
	function tab:SetIcon(newIcon: any)
		self.IconName = newIcon
		local existing = navButton:FindFirstChild("Icon")
		if existing then existing:Destroy() end
		local iconObject = createIcon(navButton, self.Window.Library.IconModule, newIcon, {Name = "Icon", BackgroundTransparency = 1, ImageColor3 = theme.Muted, TextColor3 = theme.Muted, TextSize = 16, ScaleType = Enum.ScaleType.Fit, Position = UDim2.fromOffset(12, 13), Size = UDim2.fromOffset(16,16)})
		if iconObject then
			padding.PaddingLeft = UDim.new(0, 38)
		else
			padding.PaddingLeft = UDim.new(0, 12)
		end
	end
	function tab:AddSubTab(subName: string, subIcon: string?, subDescription: string?)
		local parentTab = self
		local child = parentTab.Window:AddTab(subName, subIcon, subDescription)
		child.Button.Visible = false
		child.SubTabParent = parentTab
		child.IconName = subIcon
		table.insert(parentTab.SubTabs, child)
		local bar = create("ScrollingFrame", {Name = "SubTabs", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, -4, 0, 36), CanvasSize = UDim2.new(), ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X}, child.Page) :: ScrollingFrame
		local layout = create("UIListLayout", {FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder}, bar) :: UIListLayout
		create("UIPadding", {PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2)}, bar)
		child.Columns.Position = UDim2.fromOffset(0, 44)
		child.SubTabBar = bar
		child.SubTabButtonsByPage = {}
		local function rebuildSubTabBars()
			for _, pageOwner in ipairs(parentTab.SubTabs) do
				local pageBar = pageOwner.SubTabBar
				for _, existing in ipairs(pageBar:GetChildren()) do
					if existing:IsA("TextButton") then existing:Destroy() end
				end
				local pageLayout = pageBar:FindFirstChildOfClass("UIListLayout")
				for index, destination in ipairs(parentTab.SubTabs) do
					local tabButton = button(pageBar, destination.Name, theme, UDim2.fromOffset(math.max(88, #destination.Name * 8 + 30), 32))
					tabButton.Name = "SubTabButton_" .. tostring(index)
					tabButton.LayoutOrder = index
					if destination.IconName then
						local iconNode = createIcon(tabButton, parentTab.Window.Library.IconModule, destination.IconName, {Name = "Icon", BackgroundTransparency = 1, ImageColor3 = theme.Muted, TextColor3 = theme.Muted, TextSize = 14, ScaleType = Enum.ScaleType.Fit, Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(16, 16)})
						if iconNode then
							tabButton.TextXAlignment = Enum.TextXAlignment.Left
							create("UIPadding", {PaddingLeft = UDim.new(0, 30), PaddingRight = UDim.new(0, 8)}, tabButton)
						end
					end
					destination.SubTabButtonsByPage[pageOwner] = tabButton
					tabButton.Activated:Connect(function() destination:Show() end)
				end
				if pageLayout then
					pageBar.CanvasSize = UDim2.fromOffset(pageLayout.AbsoluteContentSize.X + 8, 0)
					if not pageOwner.SubTabBarConnection then
						pageOwner.SubTabBarConnection = pageLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
							pageBar.CanvasSize = UDim2.fromOffset(pageLayout.AbsoluteContentSize.X + 8, 0)
						end)
					end
				end
				pageOwner.Page.CanvasSize = UDim2.fromOffset(0, math.max(pageOwner.Left.AbsoluteSize.Y, pageOwner.Right.AbsoluteSize.Y) + 56)
			end
		end
		rebuildSubTabBars()
		parentTab._refreshSubTabBars = rebuildSubTabBars
		function child:Show()
			for _, other in ipairs(self.Window.Tabs) do
				other.Page.Visible = false
				if other.Button.Visible then other.Button.BackgroundColor3 = theme.Surface2 end
			end
			self.Page.Visible = true
			parentTab.Button.BackgroundColor3 = theme.AccentDark
			for _, sibling in ipairs(parentTab.SubTabs) do
				local siblingButton = sibling.SubTabButtonsByPage[self]
				if siblingButton then siblingButton.BackgroundColor3 = theme.Surface2 end
			end
			local selectedButton = self.SubTabButtonsByPage[self]
			if selectedButton then selectedButton.BackgroundColor3 = theme.AccentDark end
			self.Window:ShowTabInfo(parentTab.Name .. " / " .. self.Name, self.Description)
		end
		child.ShowTab = child.Show
		child.Hide = function(self)
			self.Page.Visible = false
			local selectedButton = self.SubTabButtonsByPage[self]
			if selectedButton then selectedButton.BackgroundColor3 = theme.Surface2 end
		end
		child.HideTab = child.Hide
		local baseSetName = child.SetName
		function child:SetName(newName: string)
			baseSetName(self, newName)
			parentTab._refreshSubTabBars()
		end
		function child:SetVisible(visible: boolean)
			self.SubTabVisible = visible
			for _, pageOwner in ipairs(parentTab.SubTabs) do
				local tabButton = self.SubTabButtonsByPage[pageOwner]
				if tabButton then tabButton.Visible = visible end
			end
			if not visible and self.Page.Visible then
				for _, nextTab in ipairs(parentTab.SubTabs) do if nextTab ~= self and nextTab.SubTabVisible ~= false then nextTab:Show(); break end end
			end
		end
		function parentTab:Show()
			for _, candidate in ipairs(self.SubTabs) do
				if candidate.SubTabVisible ~= false then candidate:Show(); return end
			end
			for _, other in ipairs(self.Window.Tabs) do other.Page.Visible = false end
			page.Visible = true
			self.Window:ShowTabInfo(self.Name, self.Description)
		end
		parentTab.ShowTab = parentTab.Show
		child.Left:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() child.Page.CanvasSize = UDim2.fromOffset(0, math.max(child.Left.AbsoluteSize.Y, child.Right.AbsoluteSize.Y) + 56) end)
		child.Right:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() child.Page.CanvasSize = UDim2.fromOffset(0, math.max(child.Left.AbsoluteSize.Y, child.Right.AbsoluteSize.Y) + 56) end)
		if #parentTab.SubTabs == 1 then child:Show() end
		return child
	end
	function tab:SetDescription(newDescription: string?) self.Description = newDescription end
	function tab:SetTooltip(tooltip: string?)
		self.Tooltip = tooltip
	end
	function tab:AddGroupbox(info: any)
		if type(info) == "string" then info = {Name = info} end
		info = info or {}
		local side = (info.Side == "Right" or info.Side == 2) and right or left
		local group = setmetatable({Tab = self, Name = info.Name or "Group", Items = {}, _order = 0}, Groupbox)
		local card = create("Frame", {Name = group.Name, BackgroundColor3 = theme.Surface, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, side) :: Frame
		corner(card, 12); outline(card, theme.Stroke)
		local titleButton = create("TextButton", {Text = group.Name, TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.BuilderSansBold, TextSize = 14, TextColor3 = theme.Text, BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -28, 0, 24), AutoButtonColor = false}, card) :: TextButton
		local description = label(card, info.Description or "", 11, theme.Muted, {Position = UDim2.fromOffset(14, 31), Size = UDim2.new(1, -28, 0, info.Description and 16 or 0), Visible = info.Description ~= nil})
		local content = create("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(12, info.Description and 52 or 38), Size = UDim2.new(1, -24, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, card)
		create("UIPadding", {PaddingBottom = UDim.new(0, 12)}, content)
		makeList(content, 8)
		group.Card, group.Container, group.DescriptionLabel = card, content, description
		local collapsed = info.Collapsed == true
		content.Visible = not collapsed
		titleButton.Activated:Connect(function() if not info.DisableCollapsing then collapsed = not collapsed; content.Visible = not collapsed end end)
		table.insert(self.Groupboxes, group)
		return group
	end
	function tab:AddLeftGroupbox(groupName: string) return self:AddGroupbox({Name = groupName, Side = "Left"}) end
	function tab:AddRightGroupbox(groupName: string) return self:AddGroupbox({Name = groupName, Side = "Right"}) end
	function tab:AddTabbox(info: any)
		if type(info) == "string" then info = {Name = info} end
		local host = self:AddGroupbox({Name = (info and info.Name) or "Options", Side = (info and info.Side) or "Left"})
		local tabs = {Tabs = {}, _host = host, MaxHeight = info and info.MaxHeight}
		function tabs:AddTab(tabName: string)
			local group = self._host
			local content = create("Frame", {Name = tabName, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = #self.Tabs == 0}, group.Container)
			makeList(content, 8)
			local result = setmetatable({Tab = group.Tab, Name = tabName, Items = {}, Container = content, Card = group.Card, _order = 0}, Groupbox)
			table.insert(group.Tab.Groupboxes, result)
			local tabButton = button(group.Container, tabName, theme, UDim2.new(1, 0, 0, 30)); tabButton.LayoutOrder = -#self.Tabs - 1
			tabButton.Activated:Connect(function() for _, t in ipairs(self.Tabs) do t.Container.Visible = false end; content.Visible = true end)
			table.insert(self.Tabs, result)
			return result
		end
		function tabs:SetMaxHeight(height: number?) self.MaxHeight = height end
		return tabs
	end
	function tab:AddLeftTabbox(tabName: string) return tab:AddTabbox({Name = tabName, Side = "Left"}) end
	function tab:AddRightTabbox(tabName: string) return tab:AddTabbox({Name = tabName, Side = "Right"}) end
	table.insert(self.Tabs, tab)
	navButton.Activated:Connect(function() tab:Show() end)
	if #self.Tabs == 1 then tab:Show() end
	return tab
end

function Window:AddCustomTab(name: any, iconName: string?, description: string?, order: number?)
	local tab = self:AddTab(name, iconName, description, order)
	tab.Left.Visible = false
	tab.Right.Visible = false
	return tab.Page, tab
end

function Window:AddKeyTab(name: any, iconName: string?)
	local tab = self:AddTab(name or "Key", iconName or "key")
	function tab:AddKeyBox(callback)
		local group = self:AddLeftGroupbox("Key entry")
		local keyInput = group:AddInput("KeyEntry_" .. self.Name, {Text = "Access key", Placeholder = "Paste your key"})
		group:AddButton({Text = "Submit key", Func = function() safeCallback(callback, keyInput.Value) end})
		return keyInput
	end
	return tab
end

local function register(group, instance, searchText)
	group._order += 1
	instance.LayoutOrder = group._order
	local item = {Instance = instance, SearchText = searchText or ""}
	table.insert(group.Items, item)
	return item
end

local function addTooltip(group, target, info)
	if type(info) == "table" and type(info.Tooltip) == "string" and info.Tooltip ~= "" then
		group.Tab.Window.Library:AddToolTip(info.Tooltip, target)
	end
end

function Groupbox:AddLabel(text: any, info: any?, id: string?)
	if type(text) == "table" then
		info = text
		text = info.Text or ""
	end
	local theme = self.Tab.Window.Library.Theme
	local l = label(self.Container, text, (info and info.Size) or 13, (info and info.Color) or theme.Muted, {Size = UDim2.new(1, 0, 0, (info and info.Height) or 24), TextWrapped = info and info.Wrap or false})
	register(self, l, text)
	local result = {Instance = l, Type = "Label", Value = text}
	function result:SetText(value) self.Value = value; l.Text = tostring(value) end
	function result:SetVisible(visible) l.Visible = visible end
	if id then self.Tab.Window.Library.Options[id] = result end
	addTooltip(self, l, info)
	return result
end
Groupbox.AddText = Groupbox.AddLabel

function Groupbox:AddDivider()
	local theme = self.Tab.Window.Library.Theme
	local line = create("Frame", {BackgroundColor3 = theme.Stroke, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1)}, self.Container)
	register(self, line, "")
	return line
end

function Groupbox:AddBlank(height: number?)
	local spacer = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height or 8)}, self.Container)
	register(self, spacer, "")
	return spacer
end

function Groupbox:SetVisible(visible: boolean)
	self.Card.Visible = visible
	return self
end
function Groupbox:Show() return self:SetVisible(true) end
function Groupbox:Hide() return self:SetVisible(false) end
function Groupbox:SetDescription(text: string?)
	self.DescriptionLabel.Text = text or ""
	self.DescriptionLabel.Visible = text ~= nil and text ~= ""
	self.DescriptionLabel.Size = UDim2.new(1, -28, 0, self.DescriptionLabel.Visible and 16 or 0)
	self.Container.Position = UDim2.fromOffset(12, self.DescriptionLabel.Visible and 52 or 38)
	return self
end

function Groupbox:AddRow(columns: number?)
	local count = math.clamp(math.floor(columns or 2), 1, 4)
	local row = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, self.Container)
	local layout = create("UIListLayout", {FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder}, row)
	local cells = {}
	for index = 1, count do
		local cell = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1 / count, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = index}, row)
		makeList(cell, 6)
		cells[index] = setmetatable({Tab = self.Tab, Name = self.Name .. " row " .. index, Items = {}, Container = cell, _order = 0}, Groupbox)
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function() row.Size = UDim2.new(1, 0, 0, layout.AbsoluteContentSize.Y) end)
	register(self, row, "")
	return table.unpack(cells)
end

function Groupbox:AddDependencyBox()
	local holder = create("Frame", {BackgroundTransparency = 1, Visible = false, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, self.Container)
	makeList(holder, 8)
	local box = setmetatable({Tab = self.Tab, Name = self.Name .. " dependency", Items = {}, Container = holder, _order = 0, Dependencies = {}}, Groupbox)
	function box:Update()
		local visible = true
		for _, dependency in ipairs(self.Dependencies) do
			local control, expected = dependency[1], dependency[2]
			if type(control.Value) == "table" then
				local found = false; for _, item in ipairs(control.Value) do if item == expected then found = true end end
				if not found then visible = false; break end
			elseif control.Value ~= expected then visible = false; break end
		end
		holder.Visible = visible
	end
	function box:SetupDependencies(dependencies)
		self.Dependencies = dependencies or {}
		for _, dependency in ipairs(self.Dependencies) do
			assert(type(dependency) == "table" and dependency[1] and dependency[2] ~= nil, "Each dependency must contain a control and expected value")
			dependency[1]:OnChanged(function() self:Update() end)
		end
		self:Update()
		return self
	end
	register(self, holder, "")
	return box
end

function Groupbox:AddTabbox(info: any?)
	info = info or {}
	local theme = self.Tab.Window.Library.Theme
	local tabbox = {Tabs = {}, Host = self}
	function tabbox:AddTab(name: string, icon: string?)
		local host = self.Host
		local buttonRow = button(host.Container, name or "Tab", theme, UDim2.new(1, 0, 0, 30))
		buttonRow.LayoutOrder = -100 + #self.Tabs
		local content = create("Frame", {Name = name or "Tab", BackgroundTransparency = 1, Visible = #self.Tabs == 0, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, host.Container)
		makeList(content, 8)
		local nested = setmetatable({Tab = host.Tab, Name = name or "Tab", Items = {}, Container = content, Card = host.Card, _order = 0}, Groupbox)
		table.insert(host.Tab.Groupboxes, nested)
		table.insert(self.Tabs, nested)
		buttonRow.Activated:Connect(function()
			for _, item in ipairs(self.Tabs) do item.Container.Visible = false end
			content.Visible = true
		end)
		return nested
	end
	return tabbox
end

function Groupbox:AddInput(id: string, info: any)
	info = info or {}
	local theme = self.Tab.Window.Library.Theme
	local control = controlObject(tostring(info.Default or ""), info.Callback)
	control.Type = "Input"; control.Id = id
	local holder = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 62)}, self.Container)
	label(holder, info.Text or id, 12, theme.Muted, {Size = UDim2.new(1, 0, 0, 20)})
	local box = create("TextBox", {
		ClearTextOnFocus = false, PlaceholderText = info.Placeholder or "Type here…",
		Text = tostring(info.Default or ""), Font = FONT, TextSize = 13,
		TextColor3 = theme.Text, PlaceholderColor3 = theme.Muted,
		TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = theme.Surface2,
		Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 38),
	}, holder) :: TextBox
	corner(box, 9); outline(box, theme.Stroke)
	create("UIPadding", {PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 11)}, box)
	function control:_render() if box.Text ~= tostring(self.Value) then box.Text = tostring(self.Value) end end
	box:GetPropertyChangedSignal("Text"):Connect(function()
		control.Value = box.Text
		if info.FireOnChange then safeCallback(control.Callback, control.Value) end
		for _, listener in ipairs(control._listeners) do safeCallback(listener, control.Value) end
	end)
	box.FocusLost:Connect(function(enterPressed)
		if info.NumberOnly then
			local number = tonumber(box.Text)
			if number == nil then control:SetValue(control.Value) else control:SetValue(number) end
		else
			control.Value = box.Text
			safeCallback(control.Callback, control.Value, enterPressed)
			for _, listener in ipairs(control._listeners) do safeCallback(listener, control.Value) end
		end
	end)
	control._setDisabled = function(_, disabled) box.TextEditable = not disabled; box.BackgroundTransparency = disabled and .45 or 0 end
	control.Instance = holder; register(self, holder, info.Text or id)
	addTooltip(self, holder, info)
	self.Tab.Window.Library.Options[id] = control
	return control
end

function Groupbox:AddButton(info: any, callback: (() -> ())?)
	if type(info) == "string" then info = {Text = info, Func = callback} end
	local theme = self.Tab.Window.Library.Theme
	local b = button(self.Container, info.Text or info.Name or "Button", theme)
	local fn = info.Func or info.Callback or callback
	b.Activated:Connect(function() safeCallback(fn) end)
	register(self, b, info.Text or info.Name)
	addTooltip(self, b, info)
	local result = {Instance = b, Group = self}
	function result:SetText(value) b.Text = tostring(value) end
	function result:AddButton(buttonInfo, onClick) return self.Group:AddButton(buttonInfo, onClick) end
	return result
end

function Groupbox:AddCheckbox(id: string, info: any)
	info = info or {}; local theme = self.Tab.Window.Library.Theme
	local control = controlObject(info.Default == true, info.Callback)
	control.Type = "Checkbox"; control.Id = id
	local row = create("TextButton", {AutoButtonColor = false, Text = "", BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, 40)}, self.Container) :: TextButton
	corner(row, 9); outline(row, theme.Stroke)
	label(row, info.Text or id, 13, theme.Text, {Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -50, 1, 0)})
	local box = create("Frame", {Position = UDim2.new(1, -34, .5, -8), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = theme.Surface3}, row); corner(box, 4); outline(box, theme.StrokeHover)
	local check = label(box, "✓", 12, theme.Text, {Size = UDim2.fromScale(1,1), TextXAlignment = Enum.TextXAlignment.Center, Visible = false})
	function control:_render() check.Visible = self.Value == true; box.BackgroundColor3 = self.Value and theme.Accent or theme.Surface3 end
	control._setDisabled = function(_, disabled) row.Active = not disabled; row.BackgroundTransparency = disabled and .4 or 0 end
	row.Activated:Connect(function() if not control.Disabled then control:SetValue(not control.Value) end end)
	control.Instance = row; control:_render(); register(self, row, info.Text or id)
	addTooltip(self, row, info)
	self.Tab.Window.Library.Options[id] = control
	control.Group = self
	function control:AddKeyPicker(keyId, keyInfo) return self.Group:AddKeyPicker(keyId, keyInfo) end
	function control:AddColorPicker(colorId, colorInfo) return self.Group:AddColorPicker(colorId, colorInfo) end
	return control
end

function Groupbox:AddKeyPicker(id: string, info: any)
	info = info or {}; local theme = self.Tab.Window.Library.Theme
	local control = controlObject(info.Default or Enum.KeyCode.Unknown, info.Callback)
	control.Type = "KeyPicker"; control.Id = id; control.Mode = info.Mode or "Press"
	local row = create("Frame", {BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, 42)}, self.Container); corner(row, 9); outline(row, theme.Stroke)
	label(row, info.Text or id, 13, theme.Text, {Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -105, 1, 0)})
	local capture = button(row, "", theme, UDim2.fromOffset(82, 28)); capture.AnchorPoint = Vector2.new(1, .5); capture.Position = UDim2.new(1, -8, .5, 0)
	local listening = false
	function control:_render()
		capture.Text = listening and "Press key…" or (if typeof(self.Value) == "EnumItem" then self.Value.Name else tostring(self.Value))
		local entry = self._keybindEntry
		if entry then
			entry.Key, entry.Enabled = self.Value, self.Toggled == true
			if entry.Refresh then entry.Refresh() end
		end
	end
	function control:SetValue(value)
		if type(value) == "string" then value = Enum.KeyCode[value] end
		if typeof(value) ~= "EnumItem" or value.EnumType ~= Enum.KeyCode then return end
		self.Value = value; self:_render(); safeCallback(self.Callback, value)
		for _, listener in ipairs(self._listeners) do safeCallback(listener, value) end
	end
	capture.Activated:Connect(function() listening = true; control:_render() end)
	local connection = UserInputService.InputBegan:Connect(function(input, processed)
		if control.Disabled then return end
		if listening then
			if input.UserInputType == Enum.UserInputType.Keyboard then listening = false; control:SetValue(input.KeyCode) end
			return
		end
		if processed or input.KeyCode ~= control.Value then return end
		if control.Mode == "Toggle" then
			control.Toggled = not control.Toggled
			control._keybindEntry.Enabled = control.Toggled
			control:_render()
			safeCallback(info.OnKey, control.Toggled, control)
		elseif control.Mode == "Press" or control.Mode == "Hold" then
			control._keybindEntry.Enabled = true
			control:_render()
			safeCallback(info.OnKey, true, control)
		elseif control.Mode == "Always" then
			control._keybindEntry.Enabled = true
			control:_render()
		end
	end)
	local ended = UserInputService.InputEnded:Connect(function(input)
		if not control.Disabled and input.KeyCode == control.Value and (control.Mode == "Hold" or control.Mode == "Press") then
			control._keybindEntry.Enabled = false
			control:_render()
			safeCallback(info.OnKey, false, control)
		end
	end)
	table.insert(self.Tab.Window._connections, connection); table.insert(self.Tab.Window._connections, ended)
	control._setDisabled = function(_, disabled) capture.Active = not disabled; row.BackgroundTransparency = disabled and .4 or 0 end
	control.Instance = row; control:_render(); register(self, row, info.Text or id)
	addTooltip(self, row, info)
	self.Tab.Window.Library.Options[id] = control
	control._keybindEntry = {Id = id, Text = info.Text or id, Key = control.Value, Mode = control.Mode, Enabled = false}
	table.insert(self.Tab.Window.Library.Keybinds, control._keybindEntry)
	self.Tab.Window.Library:RefreshKeybinds()
	return control
end

function Groupbox:AddToggle(id: string, info: any)
	info = info or {}; local theme = self.Tab.Window.Library.Theme
	local control = controlObject(info.Default == true, info.Callback)
	control.Type = "Toggle"; control.Id = id
	local row = create("TextButton", {AutoButtonColor = false, Text = "", BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, 42)}, self.Container) :: TextButton
	corner(row, 9); outline(row, theme.Stroke)
	label(row, info.Text or id, 13, theme.Text, {Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -62, 1, 0)})
	local track = create("Frame", {AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -12, .5, 0), Size = UDim2.fromOffset(34, 19), BackgroundColor3 = theme.Surface3}, row); corner(track, 10)
	local knob = create("Frame", {Position = UDim2.fromOffset(3, 3), Size = UDim2.fromOffset(13, 13), BackgroundColor3 = theme.Text}, track); corner(knob, 8)
	function control:_render()
		local on = self.Value == true
		TweenService:Create(track, TweenInfo.new(.14), {BackgroundColor3 = on and theme.Accent or theme.Surface3}):Play()
		TweenService:Create(knob, TweenInfo.new(.14), {Position = UDim2.fromOffset(on and 18 or 3, 3)}):Play()
	end
	control._setDisabled = function(_, disabled) row.Active = not disabled; row.TextTransparency = disabled and .45 or 0 end
	row.Activated:Connect(function() if not control.Disabled then control:SetValue(not control.Value) end end)
	control.Instance = row; register(self, row, info.Text or id); control:_render()
	addTooltip(self, row, info)
	self.Tab.Window.Library.Toggles[id] = control
	control.Group = self
	function control:AddKeyPicker(keyId, keyInfo) return self.Group:AddKeyPicker(keyId, keyInfo) end
	function control:AddColorPicker(colorId, colorInfo) return self.Group:AddColorPicker(colorId, colorInfo) end
	return control
end

function Groupbox:AddSlider(id: string, info: any)
	info = info or {}; assert(type(info.Min) == "number" and type(info.Max) == "number" and info.Max >= info.Min, "Slider needs numeric Min and Max >= Min")
	local theme = self.Tab.Window.Library.Theme
	local min, max = info.Min, info.Max
	assert(info.Step == nil or (type(info.Step) == "number" and info.Step > 0), "Slider Step must be a positive number")
	local control = controlObject(math.clamp(tonumber(info.Default) or min, min, max), info.Callback)
	control.Type = "Slider"; control.Id = id; control.Min = min; control.Max = max
	local box = create("Frame", {BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, 62)}, self.Container); corner(box, 9); outline(box, theme.Stroke)
	label(box, info.Text or id, 13, theme.Text, {Position = UDim2.fromOffset(12, 5), Size = UDim2.new(1, -80, 0, 22)})
	local valueLabel = label(box, "", 12, theme.Muted, {Position = UDim2.new(1, -66, 0, 5), Size = UDim2.fromOffset(54, 22), TextXAlignment = Enum.TextXAlignment.Right})
	local rail = create("Frame", {Active = true, BackgroundColor3 = theme.Surface3, Position = UDim2.new(0, 12, 0, 39), Size = UDim2.new(1, -24, 0, 6)}, box); corner(rail, 4)
	local fill = create("Frame", {BackgroundColor3 = theme.Accent, Size = UDim2.new(0, 0, 1, 0)}, rail); corner(fill, 4)
	local dragging = false
	function control:_render()
		local alpha = max == min and 0 or (self.Value - min) / (max - min)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		local precision = info.Rounding or 0
		valueLabel.Text = string.format("%.*f%s", precision, self.Value, info.Suffix or "")
	end
	local function setFromX(x)
		local alpha = math.clamp((x - rail.AbsolutePosition.X) / math.max(rail.AbsoluteSize.X, 1), 0, 1)
		local value = min + (max - min) * alpha
		local step = info.Step or ((info.Rounding and info.Rounding > 0) and 10 ^ -info.Rounding or 1)
		value = math.clamp(math.floor(value / step + .5) * step, min, max)
		if value ~= control.Value then control:SetValue(value) end
	end
	function control:SetValue(value)
		local number = tonumber(value)
		if not number then return end
		number = math.clamp(number, min, max)
		local step = info.Step or ((info.Rounding and info.Rounding > 0) and 10 ^ -info.Rounding or 1)
		if max ~= min then number = math.clamp(math.floor(number / step + .5) * step, min, max) end
		self.Value = number
		self:_render()
		safeCallback(self.Callback, number)
		for _, listener in ipairs(self._listeners) do safeCallback(listener, number) end
	end
	rail.InputBegan:Connect(function(input) if not control.Disabled and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then dragging = true; setFromX(input.Position.X) end end)
	table.insert(self.Tab.Window._connections, UserInputService.InputChanged:Connect(function(input) if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then setFromX(input.Position.X) end end))
	table.insert(self.Tab.Window._connections, UserInputService.InputEnded:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end end))
	control._setDisabled = function(_, disabled) rail.Active = not disabled; box.BackgroundTransparency = disabled and .35 or 0 end
	control.Instance = box; register(self, box, info.Text or id); control:_render()
	addTooltip(self, box, info)
	self.Tab.Window.Library.Options[id] = control
	return control
end

local function makeDropdown(group, id, info, searchable, multi)
	info = info or {}; local theme = group.Tab.Window.Library.Theme
	local values = info.Values or {}
	local default = info.Default
	if multi then default = type(default) == "table" and table.clone(default) or {} elseif default == nil and not info.AllowNull then default = values[1] end
	local control = controlObject(default, info.Callback); control.Type = multi and "MultiDropdown" or "Dropdown"; control.Id = id; control.Values = values
	local holder = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, searchable and 92 or 62)}, group.Container)
	label(holder, info.Text or id, 12, theme.Muted, {Size = UDim2.new(1, 0, 0, 20)})
	local searchBox
	if searchable then
		searchBox = create("TextBox", {ClearTextOnFocus = false, PlaceholderText = "Search…", Text = "", Font = FONT, TextSize = 12, TextColor3 = theme.Text, PlaceholderColor3 = theme.Muted, BackgroundColor3 = theme.Surface, Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 32)}, holder) :: TextBox
		corner(searchBox, 8); outline(searchBox, theme.Stroke)
	end
	local selector = create("TextButton", {AutoButtonColor = false, Text = "", BackgroundColor3 = theme.Surface2, Position = UDim2.fromOffset(0, searchable and 56 or 22), Size = UDim2.new(1, 0, 0, 34)}, holder) :: TextButton
	corner(selector, 8); outline(selector, theme.Stroke)
	local caption = label(selector, "", 12, theme.Text, {Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -30, 1, 0)})
	local arrow = label(selector, "⌄", 16, theme.Muted, {Position = UDim2.new(1, -26, 0, 0), Size = UDim2.fromOffset(18, 34), TextXAlignment = Enum.TextXAlignment.Center})
	local popup = create("ScrollingFrame", {Visible = false, BackgroundColor3 = theme.Surface, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, 3), Size = UDim2.new(1, 0, 0, math.min(160, 32 * math.max(#values, 1))), CanvasSize = UDim2.new(), ScrollBarThickness = 3, ZIndex = 20}, selector) :: ScrollingFrame
	corner(popup, 8); outline(popup, theme.Stroke); local layout = makeList(popup, 2)
	local function contains(value)
		if multi then for _, selected in ipairs(control.Value) do if selected == value then return true end end; return false end
		return control.Value == value
	end
	function control:_render()
		if multi then caption.Text = #self.Value == 0 and (info.Placeholder or "Select options") or table.concat(self.Value, ", ")
		else caption.Text = self.Value == nil and (info.Placeholder or "Select an option") or tostring(self.Value) end
		for _, child in ipairs(popup:GetChildren()) do if child:IsA("TextButton") then child:Destroy() end end
		for index, value in ipairs(self.Values) do
			local text = tostring(value)
			local matches = not searchable or searchBox.Text == "" or string.find(string.lower(text), string.lower(searchBox.Text), 1, true) ~= nil
			if matches then
				local option = create("TextButton", {AutoButtonColor = false, Text = (contains(value) and "✓  " or "    ") .. text, TextXAlignment = Enum.TextXAlignment.Left, Font = FONT, TextSize = 12, TextColor3 = contains(value) and theme.Accent or theme.Text, BackgroundColor3 = theme.Surface, Size = UDim2.new(1, -6, 0, 28), Position = UDim2.fromOffset(3, 0), LayoutOrder = index, ZIndex = 21}, popup) :: TextButton
				option.Activated:Connect(function()
					if multi then
						local nextValue = table.clone(control.Value); local found
						for i, selected in ipairs(nextValue) do if selected == value then table.remove(nextValue, i); found = true; break end end
						if not found then table.insert(nextValue, value) end
						control:SetValue(nextValue)
					else control:SetValue(value); popup.Visible = false end
				end)
			end
		end
		popup.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 4)
	end
	control._setDisabled = function(_, disabled) selector.Active = not disabled; selector.BackgroundTransparency = disabled and .45 or 0 end
	selector.Activated:Connect(function() if not control.Disabled then popup.Visible = not popup.Visible end end)
	if searchBox then searchBox:GetPropertyChangedSignal("Text"):Connect(function() control:_render() end) end
	control.SetValues = function(self, nextValues)
		self.Values = nextValues or {}
		if not multi then
			local exists = false
			for _, value in ipairs(self.Values) do if value == self.Value then exists = true; break end end
			if not exists then self.Value = if info.AllowNull then nil else self.Values[1] end
		end
		self:_render()
	end
	control.Instance = holder; control:_render(); register(group, holder, info.Text or id)
	addTooltip(group, holder, info)
	group.Tab.Window.Library.Options[id] = control
	return control
end

function Groupbox:AddDropdown(id: string, info: any) return makeDropdown(self, id, info, info and info.Searchable == true, info and info.Multi == true) end
function Groupbox:AddSearchDropdown(id: string, info: any) return makeDropdown(self, id, info, true, false) end
function Groupbox:AddMultiDropdown(id: string, info: any) return makeDropdown(self, id, info, info and info.Searchable == true, true) end
function Groupbox:AddDisabledDropdown(id: string, info: any)
	local control = makeDropdown(self, id, info, info and info.Searchable == true, info and info.Multi == true)
	control:SetDisabled(true)
	return control
end

function Groupbox:AddColorPicker(id: string, info: any)
	info = info or {}; local theme = self.Tab.Window.Library.Theme
	local control = controlObject(info.Default or theme.Accent, info.Callback); control.Type = "ColorPicker"; control.Id = id
	local row = create("Frame", {BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, 42)}, self.Container); corner(row, 9); outline(row, theme.Stroke)
	label(row, info.Text or id, 13, theme.Text, {Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -62, 1, 0)})
	local swatch = create("TextButton", {Text = "", AutoButtonColor = false, BackgroundColor3 = control.Value, AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -10, .5, 0), Size = UDim2.fromOffset(32, 24)}, row); corner(swatch, 6); outline(swatch, theme.Stroke)
	local popup = create("Frame", {Visible = false, BackgroundColor3 = theme.Surface, Position = UDim2.new(1, -226, 1, 4), Size = UDim2.fromOffset(216, 148), ZIndex = 15}, row); corner(popup, 9); outline(popup, theme.Stroke)
	local canvas = create("Frame", {Active = true, BackgroundColor3 = Color3.new(1,0,0), Position = UDim2.fromOffset(8,8), Size = UDim2.fromOffset(164,96), ZIndex = 16}, popup); corner(canvas, 6)
	local whiteFade = create("Frame", {BackgroundColor3 = Color3.new(1,1,1), Size = UDim2.fromScale(1,1), ZIndex = 17}, canvas)
	create("UIGradient", {Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0,0), NumberSequenceKeypoint.new(1,1)})}, whiteFade)
	local blackFade = create("Frame", {BackgroundColor3 = Color3.new(0,0,0), Size = UDim2.fromScale(1,1), ZIndex = 18}, canvas)
	create("UIGradient", {Rotation = 90, Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0,1), NumberSequenceKeypoint.new(1,0)})}, blackFade)
	local marker = create("Frame", {AnchorPoint = Vector2.new(.5,.5), BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(10,10), ZIndex = 19}, canvas); corner(marker, 6); outline(marker, Color3.new(1,1,1))
	local hueRail = create("Frame", {Active = true, BackgroundColor3 = Color3.new(1,1,1), Position = UDim2.fromOffset(178,8), Size = UDim2.fromOffset(16,96), ZIndex = 16}, popup); corner(hueRail, 6)
	local huePoints = {}
	for index = 0, 6 do table.insert(huePoints, ColorSequenceKeypoint.new(index/6, Color3.fromHSV(index/6,1,1))) end
	create("UIGradient", {Color = ColorSequence.new(huePoints), Rotation = 90}, hueRail)
	local hueMarker = create("Frame", {AnchorPoint = Vector2.new(.5,.5), BackgroundColor3 = Color3.new(1,1,1), Size = UDim2.new(1,4,0,4), ZIndex = 19}, hueRail); corner(hueMarker, 3); outline(hueMarker, theme.Background)
	local hex = create("TextBox", {Text = control.Value:ToHex(), ClearTextOnFocus = false, Font = FONT, TextSize = 11, TextColor3 = theme.Text, BackgroundColor3 = theme.Surface2, Position = UDim2.fromOffset(8,112), Size = UDim2.fromOffset(100,26), ZIndex = 16}, popup) :: TextBox; corner(hex, 6)
	local alpha = create("TextBox", {Text = tostring(info.Transparency or 1), PlaceholderText = "Alpha 0–1", ClearTextOnFocus = false, Font = FONT, TextSize = 11, TextColor3 = theme.Text, BackgroundColor3 = theme.Surface2, Position = UDim2.fromOffset(116,112), Size = UDim2.fromOffset(84,26), ZIndex = 16}, popup) :: TextBox; corner(alpha, 6)
	local hueValue, saturationValue, brightnessValue = control.Value:ToHSV()
	local transparency = math.clamp(tonumber(info.Transparency) or 1, 0, 1)
	control.Transparency = transparency
	function control:_render()
		swatch.BackgroundColor3 = self.Value
		hueValue, saturationValue, brightnessValue = self.Value:ToHSV()
		canvas.BackgroundColor3 = Color3.fromHSV(hueValue, 1, 1)
		marker.Position = UDim2.new(saturationValue, 0, 1 - brightnessValue, 0)
		hueMarker.Position = UDim2.new(.5, 0, hueValue, 0)
		if not hex:IsFocused() then hex.Text = self.Value:ToHex() end
	end
	swatch.Activated:Connect(function() popup.Visible = not popup.Visible end)
	local function updateSV(inputX, inputY)
		saturationValue = math.clamp((inputX - canvas.AbsolutePosition.X) / math.max(canvas.AbsoluteSize.X,1),0,1)
		brightnessValue = 1 - math.clamp((inputY - canvas.AbsolutePosition.Y) / math.max(canvas.AbsoluteSize.Y,1),0,1)
		control:SetValue(Color3.fromHSV(hueValue,saturationValue,brightnessValue))
	end
	local function updateHue(inputY)
		hueValue = math.clamp((inputY - hueRail.AbsolutePosition.Y) / math.max(hueRail.AbsoluteSize.Y,1),0,1)
		control:SetValue(Color3.fromHSV(hueValue,saturationValue,brightnessValue))
	end
	local draggingSV, draggingHue = false, false
	canvas.InputBegan:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then draggingSV = true; updateSV(input.Position.X,input.Position.Y) end end)
	hueRail.InputBegan:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then draggingHue = true; updateHue(input.Position.Y) end end)
	table.insert(self.Tab.Window._connections, UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			if draggingSV then updateSV(input.Position.X,input.Position.Y) elseif draggingHue then updateHue(input.Position.Y) end
		end
	end))
	local inputEndedConnection = UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			draggingSV = false
			draggingHue = false
		end
	end)
	table.insert(self.Tab.Window._connections, inputEndedConnection)
	hex.FocusLost:Connect(function()
		local ok, color = pcall(Color3.fromHex, hex.Text:gsub("^#", ""))
		if ok then control:SetValue(color) else hex.Text = control.Value:ToHex() end
	end)
	control.SetTransparency = function(self, value)
		transparency = math.clamp(tonumber(value) or 1, 0, 1); alpha.Text = tostring(transparency)
		self.Transparency = transparency
		if info.TransparencyCallback then safeCallback(info.TransparencyCallback, transparency) end
	end
	alpha.FocusLost:Connect(function() control:SetTransparency(alpha.Text) end)
	control.Instance = row; register(self, row, info.Text or id); control:_render()
	addTooltip(self, row, info)
	self.Tab.Window.Library.Options[id] = control
	return control
end

function Groupbox:AddColorPickerAlpha(id: string, info: any)
	return self:AddColorPicker(id, info)
end

function Groupbox:AddImage(id: string, info: any)
	info = info or {}
	local theme = self.Tab.Window.Library.Theme
	local holder = create("Frame", {BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, info.Height or 120)}, self.Container)
	corner(holder, 9); outline(holder, theme.Stroke)
	local image = create("ImageLabel", {Name = id, BackgroundTransparency = 1, Image = info.Image or info.Asset or "", ScaleType = info.ScaleType or Enum.ScaleType.Fit, Size = UDim2.new(1, -16, 1, -16), Position = UDim2.fromOffset(8, 8)}, holder) :: ImageLabel
	if info.Caption then label(holder, info.Caption, 11, theme.Muted, {AnchorPoint = Vector2.new(0,1), Position = UDim2.new(0,8,1,-6), Size = UDim2.new(1,-16,0,16)}) end
	local control = {Type = "Image", Instance = holder, Image = image}
	function control:SetImage(asset) image.Image = tostring(asset or "") end
	function control:SetVisible(visible) holder.Visible = visible end
	register(self, holder, info.Caption or id)
	return control
end

function Groupbox:AddVideo(id: string, info: any)
	info = info or {}
	local theme = self.Tab.Window.Library.Theme
	local wrapper = create("Frame", {BackgroundColor3 = theme.Surface2, Size = UDim2.new(1, 0, 0, info.Height or 180)}, self.Container)
	corner(wrapper, 9); outline(wrapper, theme.Stroke)
	local video = create("VideoFrame", {Name = id, BackgroundTransparency = 1, Video = info.Video or info.Asset or "", Size = UDim2.new(1,-12,1,-42), Position = UDim2.fromOffset(6,6), Looped = info.Looped == true, Volume = info.Volume or 1}, wrapper) :: VideoFrame
	local play = button(wrapper, "Play", theme, UDim2.fromOffset(78, 28)); play.AnchorPoint = Vector2.new(0,1); play.Position = UDim2.new(0,8,1,-8)
	local status = label(wrapper, "Ready", 11, theme.Muted, {AnchorPoint = Vector2.new(1,1), Position = UDim2.new(1,-8,1,-8), Size = UDim2.new(1,-96,0,24), TextXAlignment = Enum.TextXAlignment.Right})
	local control = {Type = "Video", Instance = wrapper, VideoFrame = video}
	function control:Play() video:Play(); play.Text = "Pause"; status.Text = "Playing" end
	function control:Pause() video:Pause(); play.Text = "Play"; status.Text = "Paused" end
	function control:SetVideo(asset) video.Video = tostring(asset or ""); status.Text = "Ready" end
	play.Activated:Connect(function() if video.IsPlaying then control:Pause() else control:Play() end end)
	video.Ended:Connect(function() play.Text = "Play"; status.Text = "Ended" end)
	register(self, wrapper, info.Text or id)
	return control
end

function Groupbox:AddViewport(id: string, info: any)
	info = info or {}
	local theme = self.Tab.Window.Library.Theme
	local viewport = create("ViewportFrame", {Name = id, BackgroundColor3 = theme.Surface2, Size = UDim2.new(1,0,0,info.Height or 180), Ambient = info.Ambient or Color3.fromRGB(180,180,180), LightColor = info.LightColor or Color3.new(1,1,1), LightDirection = info.LightDirection or Vector3.new(-1,-1,-1)}, self.Container) :: ViewportFrame
	corner(viewport, 9); outline(viewport, theme.Stroke)
	local world = create("WorldModel", {}, viewport) :: WorldModel
	local camera = create("Camera", {FieldOfView = info.FieldOfView or 35}, viewport) :: Camera
	viewport.CurrentCamera = camera
	local control = {Type = "Viewport", Instance = viewport, ViewportFrame = viewport, WorldModel = world, Camera = camera}
	function control:SetModel(model: Model?)
		world:ClearAllChildren()
		if not model then return end
		local ok, clone = pcall(function() return model:Clone() end)
		if not ok or not clone then return false end
		clone.Parent = world
		local boundsFrame, boundsSize = clone:GetBoundingBox()
		clone:PivotTo(CFrame.new(-boundsFrame.Position) * clone:GetPivot())
		local radius = math.max(boundsSize.X, boundsSize.Y, boundsSize.Z, 1)
		camera.CFrame = CFrame.lookAt(Vector3.new(0, radius * .2, radius * 2.6), Vector3.zero)
		return true
	end
	if info.Model then control:SetModel(info.Model) end
	register(self, viewport, info.Text or id)
	return control
end

function Groupbox:AddPassthrough(id: string, size: UDim2?)
	local container = create("Frame", {Name = id, BackgroundTransparency = 1, Size = size or UDim2.new(1,0,0,120)}, self.Container) :: Frame
	local control = {Type = "Passthrough", Instance = container, Container = container}
	function control:SetVisible(visible) container.Visible = visible end
	register(self, container, id)
	return container, control
end

function Window:AddDialog(id: string, info: any)
	if type(id) == "table" and info == nil then
		info = id
		id = info.Id or info.Name or info.Title or "Dialog"
	end
	if type(info) ~= "table" then info = {Title = tostring(info or "Dialog")} end
	id = tostring(id or info.Id or info.Name or info.Title or "Dialog")
	local theme = self.Library.Theme
	local overlay = create("Frame", {BackgroundColor3 = Color3.new(0,0,0), BackgroundTransparency = .35, Size = UDim2.fromScale(1,1), Visible = false, ZIndex = 50}, self.Root)
	local outside = create("TextButton", {Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(1,1), ZIndex = 50}, overlay) :: TextButton
	local card = create("Frame", {AnchorPoint = Vector2.new(.5,.5), Position = UDim2.fromScale(.5,.5), Size = UDim2.fromOffset(380, 190), BackgroundColor3 = theme.Surface, ZIndex = 51}, overlay); corner(card, 14); outline(card, theme.Stroke)
	local titleLabel = label(card, info.Title or id, 18, theme.Text, {Position = UDim2.fromOffset(18, 16), Size = UDim2.new(1,-36,0,28), Font = Enum.Font.BuilderSansBold, ZIndex = 52})
	local description = label(card, info.Content or info.Description or info.Message or "", 13, theme.Muted, {Position = UDim2.fromOffset(18, 52), Size = UDim2.new(1,-36,0,66), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 52})
	local cancel = button(card, info.CancelText or "Close", theme, UDim2.new(.46, -6, 0, 38)); cancel.Position = UDim2.new(.04,0,1,-52); cancel.ZIndex = 52
	local confirm = button(card, info.ConfirmText or "Okay", theme, UDim2.new(.46, -6, 0, 38)); confirm.Position = UDim2.new(.52,0,1,-52); confirm.BackgroundColor3 = theme.AccentDark; confirm.ZIndex = 52
	local dialog = {Instance = overlay, FooterButtons = {}}
	cancel.Activated:Connect(function() safeCallback(info.OnCancel); if info.AutoDismiss ~= false then dialog:Dismiss() end end)
	confirm.Activated:Connect(function() safeCallback(info.OnConfirm); if info.AutoDismiss ~= false then dialog:Dismiss() end end)
	function dialog:Show() overlay.Visible = true end
	function dialog:Hide() overlay.Visible = false end
	function dialog:Dismiss() overlay.Visible = false; if info.OnDismiss then safeCallback(info.OnDismiss) end end
	function dialog:SetTitle(text) titleLabel.Text = text end
	function dialog:SetDescription(text) description.Text = text or "" end
	function dialog:SetButtonDisabled(buttonId, disabled)
		local target = buttonId == "Cancel" and cancel or buttonId == "Confirm" and confirm or self.FooterButtons[buttonId]
		if target then target.Active = not disabled; target.AutoButtonColor = not disabled; target.TextTransparency = disabled and .5 or 0 end
	end
	local function positionFooterButtons()
		local ordered = {}
		for buttonId, buttonObject in pairs(dialog.FooterButtons) do table.insert(ordered, {Id = buttonId, Button = buttonObject}) end
		table.sort(ordered, function(a, b) return (a.Button.LayoutOrder or 0) < (b.Button.LayoutOrder or 0) end)
		card.Size = UDim2.fromOffset(380, 250)
		cancel.Position = UDim2.new(.04, 0, 1, -82)
		confirm.Position = UDim2.new(.52, 0, 1, -82)
		local offset = 18
		for _, item in ipairs(ordered) do
			local b = item.Button
			b.AnchorPoint = Vector2.new(1, 1)
			b.Position = UDim2.new(1, -offset, 1, -10)
			offset += b.Size.X.Offset + 8
		end
	end
	function dialog:AddFooterButton(buttonId, buttonInfo)
		buttonInfo = buttonInfo or {}
		local b = button(card, buttonInfo.Text or buttonId, theme, UDim2.fromOffset(buttonInfo.Width or 100, 34))
		b.LayoutOrder = buttonInfo.Order or (#self.FooterButtons + 1)
		b.ZIndex = 52
		b.Activated:Connect(function() safeCallback(buttonInfo.Func or buttonInfo.Callback, dialog); if buttonInfo.Dismiss ~= false then dialog:Dismiss() end end)
		self.FooterButtons[buttonId] = b
		positionFooterButtons()
		return b
	end
	function dialog:RemoveFooterButton(buttonId)
		local b = self.FooterButtons[buttonId]
		if b then self.FooterButtons[buttonId] = nil; b:Destroy(); positionFooterButtons() end
	end
	function dialog:SetButtonOrder(buttonId, order)
		local b = self.FooterButtons[buttonId]
		if b then b.LayoutOrder = order; positionFooterButtons() end
	end
	for _, buttonInfo in ipairs(info.FooterButtons or {}) do
		dialog:AddFooterButton(buttonInfo.Id or buttonInfo.Name or buttonInfo.Text or "Action", buttonInfo)
	end
	self[id] = dialog
	outside.Activated:Connect(function() if info.OutsideClickDismiss ~= false then dialog:Dismiss() end end)
	table.insert(self._connections, UserInputService.InputBegan:Connect(function(input, processed)
		if overlay.Visible and not processed and input.KeyCode == Enum.KeyCode.Escape and info.EscapeDismiss ~= false then dialog:Dismiss() end
	end))
	return dialog
end
Window.AddDialogue = Window.AddDialog

function Window:Destroy()
	for _, connection in ipairs(self._connections) do connection:Disconnect() end
	if self.MobileButton then self.MobileButton:Destroy() end
	if self.Root then self.Root:Destroy() end
end

function Library:Destroy()
	for _, callback in ipairs(self._unloadCallbacks) do safeCallback(callback) end
	for _, window in ipairs(self.Windows) do window:Destroy() end
	for _, connection in ipairs(self._connections) do connection:Disconnect() end
	if self.Gui then self.Gui:Destroy() end
end

Library.Unload = Library.Destroy

function Library:OnUnload(callback: () -> ())
	assert(type(callback) == "function", "OnUnload expects a function")
	table.insert(self._unloadCallbacks, callback)
	return callback
end

function Library:Toggle(visible: boolean?)
	local anyVisible = false
	for _, window in ipairs(self.Windows) do
		window:Toggle(if visible == nil then not window.Root.Visible else visible)
		anyVisible = anyVisible or window.Root.Visible
	end
	return anyVisible
end

function Library:SetFontSize(size: number)
	for _, descendant in ipairs(self.Gui:GetDescendants()) do
		if descendant:IsA("TextLabel") or descendant:IsA("TextButton") or descendant:IsA("TextBox") then
			descendant.TextSize = math.max(8, size + (descendant:GetAttribute("FontSizeOffset") or 0))
		end
	end
end

function Library:SetTheme(themeSpec: any)
	local nextTheme = if type(themeSpec) == "string" then Library.Themes[themeSpec] else themeSpec
	if type(nextTheme) ~= "table" then return false, "Unknown theme" end
	local oldTheme = table.clone(self.Theme)
	local merged = table.clone(DEFAULT_THEME)
	for key, value in pairs(nextTheme) do merged[key] = value end
	local function remap(color)
		for key, oldColor in pairs(oldTheme) do
			if typeof(oldColor) == "Color3" and color == oldColor then return merged[key] end
		end
		return color
	end
	for _, object in ipairs(self.Gui:GetDescendants()) do
		if object:IsA("GuiObject") then
			object.BackgroundColor3 = remap(object.BackgroundColor3)
			if object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox") then object.TextColor3 = remap(object.TextColor3) end
			if object:IsA("ImageLabel") or object:IsA("ImageButton") then object.ImageColor3 = remap(object.ImageColor3) end
		end
		if object:IsA("UIStroke") then object.Color = remap(object.Color) end
		if object:IsA("UIGradient") then
			local points = {}
			for _, point in ipairs(object.Color.Keypoints) do table.insert(points, ColorSequenceKeypoint.new(point.Time, remap(point.Value))) end
			object.Color = ColorSequence.new(points)
		end
	end
	for key in pairs(self.Theme) do self.Theme[key] = nil end
	for key, value in pairs(merged) do self.Theme[key] = value end
	self.ThemeName = if type(themeSpec) == "string" then themeSpec else "Custom"
	return true
end

function Library:BuildThemeSection(tab: any)
	local group = tab:AddRightGroupbox("Appearance")
	local names = {}
	for name in pairs(Library.Themes) do table.insert(names, name) end
	table.sort(names)
	group:AddDropdown("ThemePreset", {Text = "Theme", Values = names, Default = self.ThemeName ~= "Custom" and self.ThemeName or "Default", Callback = function(name) self:SetTheme(name) end})
	group:AddColorPicker("ThemeAccent", {Text = "Accent color", Default = self.Theme.Accent, Callback = function(color) self:SetTheme({Accent = color}) end})
	return group
end

function Library:BuildConfigSection(tab: any)
	local group = tab:AddRightGroupbox("Config")
	local field = group:AddInput("ConfigJson", {Text = "Config JSON", Placeholder = "Use Export to fill this field"})
	group:AddButton({Text = "Export config", Func = function() field:SetValue(self:EncodeConfig()) end})
	group:AddButton({Text = "Apply config", Func = function()
		local ok, message = self:ApplyConfig(field.Value)
		self:Notify(ok and "Configuration applied" or message, 3, ok and "success" or "error")
	end})
	return group
end

function Library:AddToolTip(text: string, target: GuiObject)
	local theme = self.Theme
	local popup = create("TextLabel", {
		Visible = false, BackgroundColor3 = theme.Surface, TextColor3 = theme.Text,
		Text = text, TextSize = 12, Font = FONT, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center,
		AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromOffset(280, 28),
		ZIndex = 100, Parent = self.Gui,
	}) :: TextLabel
	corner(popup, 7); outline(popup, theme.Stroke)
	create("UIPadding", {PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4)}, popup)
	local enter = target.MouseEnter:Connect(function()
		popup.Position = UDim2.fromOffset(target.AbsolutePosition.X, target.AbsolutePosition.Y + target.AbsoluteSize.Y + 5)
		popup.Visible = true
	end)
	local leave = target.MouseLeave:Connect(function() popup.Visible = false end)
	table.insert(self._connections, enter); table.insert(self._connections, leave)
	return {
		Instance = popup,
		Disconnect = function() enter:Disconnect(); leave:Disconnect(); popup:Destroy() end,
	}
end

function Library:Notify(message: string, duration: number?, kind: string?)
	local theme = self.Theme
	local area = self._notificationArea
	if not area then
		area = create("Frame", {Name = "Notifications", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 18), Size = UDim2.fromOffset(320, 0), AutomaticSize = Enum.AutomaticSize.Y}, self.Gui)
		makeList(area, 8); self._notificationArea = area
	end
	local color = kind == "success" and theme.Success or kind == "error" and theme.Error or theme.Accent
	local toast = create("Frame", {BackgroundColor3 = theme.Surface, Size = UDim2.new(1, 0, 0, 62), BackgroundTransparency = 1}, area)
	corner(toast, 11); outline(toast, theme.Stroke)
	create("Frame", {BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.new(0, 3, 1, -20), Position = UDim2.fromOffset(0, 10)}, toast)
	label(toast, tostring(message), 13, theme.Text, {Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -26, 1, -16), TextWrapped = true})
	TweenService:Create(toast, TweenInfo.new(.18), {BackgroundTransparency = 0}):Play()
	task.delay(duration or 3, function()
		if toast.Parent then
			local fade = TweenService:Create(toast, TweenInfo.new(.18), {BackgroundTransparency = 1})
			fade:Play(); fade.Completed:Wait(); toast:Destroy()
		end
	end)
	return toast
end

function Library:CreateKeybindMenu(window: any?, title: string?)
	local theme = self.Theme
	local root = create("Frame", {Name = "KeybindMenu", BackgroundColor3 = theme.Surface, Position = UDim2.fromOffset(32, 160), Size = UDim2.fromOffset(250, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = self.Gui})
	corner(root, 12); outline(root, theme.Stroke)
	label(root, title or "Active keybinds", 14, theme.Text, {Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 0, 22), Font = Enum.Font.BuilderSansBold})
	local list = create("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 36), Size = UDim2.new(1, -24, 0, 0), AutomaticSize = Enum.AutomaticSize.Y}, root)
	local layout = makeList(list, 5)
	local function refresh()
		for _, child in ipairs(list:GetChildren()) do if not child:IsA("UIListLayout") then child:Destroy() end end
		for _, keybind in ipairs(self.Keybinds) do
			local show = keybind.Key ~= Enum.KeyCode.Unknown
			if self.KeybindMode == "Active" then show = show and keybind.Enabled end
			if self.KeybindMode == "Toggled" then show = show and keybind.Mode == "Toggle" and keybind.Enabled end
			if show then
				local row = create("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20)}, list)
				label(row, keybind.Text, 12, theme.Muted, {Size = UDim2.new(1, -82, 1, 0)})
				local state = keybind.Mode == "Toggle" and (keybind.Enabled and "On" or "Off") or keybind.Mode == "Always" and "Always" or keybind.Key.Name
				label(row, state, 12, keybind.Enabled and theme.Accent or theme.Text, {Position = UDim2.new(1, -78, 0, 0), Size = UDim2.fromOffset(78, 20), TextXAlignment = Enum.TextXAlignment.Right})
			end
		end
	end
	for _, keybind in ipairs(self.Keybinds) do keybind.Refresh = refresh end
	table.insert(self._keybindRefreshers, refresh)
	refresh()
	local result = {Instance = root}
	function result:Refresh() refresh() end
	function result:SetVisible(visible) root.Visible = visible end
	function result:Destroy() root:Destroy() end
	return result
end

function Library:SetKeybindMode(mode: string)
	assert(mode == "All" or mode == "Active" or mode == "Toggled", "Mode must be All, Active, or Toggled")
	self.KeybindMode = mode
	self:RefreshKeybinds()
end

function Library:RefreshKeybinds()
	for _, refresh in ipairs(self._keybindRefreshers) do refresh() end
end

local function packValue(value)
	if typeof(value) == "Color3" then
		return {__type = "Color3", R = value.R, G = value.G, B = value.B}
	elseif typeof(value) == "EnumItem" then
		return {__type = "EnumItem", Enum = tostring(value.EnumType), Name = value.Name}
	elseif type(value) == "table" then
		local result = {}
		for key, item in pairs(value) do result[key] = packValue(item) end
		return result
	end
	return value
end

local function unpackValue(value)
	if type(value) ~= "table" then return value end
	if value.__type == "Color3" then return Color3.new(value.R, value.G, value.B) end
	if value.__type == "EnumItem" then
		local enumName = string.match(value.Enum or "", "Enum%.(.+)")
		local enum = enumName and Enum[enumName]
		return enum and enum[value.Name] or nil
	end
	local result = {}
	for key, item in pairs(value) do result[key] = unpackValue(item) end
	return result
end

function Library:GetConfig()
	local config = {}
	for id, control in pairs(self.Options) do
		if control.Value ~= nil then
			config[id] = control.Type == "ColorPicker" and {__type = "Color3Alpha", Color = packValue(control.Value), Transparency = control.Transparency} or packValue(control.Value)
		end
	end
	for id, control in pairs(self.Toggles) do config[id] = packValue(control.Value) end
	return config
end

function Library:EncodeConfig()
	return game:GetService("HttpService"):JSONEncode(self:GetConfig())
end

function Library:ApplyConfig(config: any)
	if type(config) == "string" then
		local ok, decoded = pcall(function() return game:GetService("HttpService"):JSONDecode(config) end)
		if not ok then return false, "Invalid config JSON" end
		config = decoded
	end
	if type(config) ~= "table" then return false, "Config must be a table or JSON string" end
	for id, rawValue in pairs(config) do
		local control = self.Options[id] or self.Toggles[id]
		if control and type(control.SetValue) == "function" then
			if control.Type == "ColorPicker" and type(rawValue) == "table" and rawValue.__type == "Color3Alpha" then
				control:SetValue(unpackValue(rawValue.Color))
				if control.SetTransparency then control:SetTransparency(rawValue.Transparency) end
			else
				control:SetValue(unpackValue(rawValue))
			end
		end
	end
	return true
end

function Library:AddDraggableLabel(text: string, iconName: string?, iconPosition: string?)
	local theme = self.Theme
	local frame = create("TextButton", {AutoButtonColor = false, Text = "", BackgroundColor3 = theme.Surface, Size = UDim2.fromOffset(240, 38), Position = UDim2.fromOffset(20, 20)}, self.Gui) :: TextButton
	corner(frame, 10); outline(frame, theme.Stroke)
	local caption = label(frame, text or "", 13, theme.Text, {Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0)})
	local dragging, start, origin = false, nil, nil
	frame.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true; start = input.Position; origin = frame.Position
			input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
		end
	end)
	local move = UserInputService.InputChanged:Connect(function(input)
		if dragging and start and origin and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - start; frame.Position = UDim2.new(origin.X.Scale, origin.X.Offset + delta.X, origin.Y.Scale, origin.Y.Offset + delta.Y)
		end
	end)
	table.insert(self._connections, move)
	local result = {Instance = frame}
	function result:SetText(value) caption.Text = tostring(value) end
	function result:SetVisible(value) frame.Visible = value end
	function result:Destroy() move:Disconnect(); frame:Destroy() end
	if not self.Watermark then self.Watermark = result end
	return result
end

function Library:SetWatermark(text: string)
	if not self.Watermark then self.Watermark = self:AddDraggableLabel(text) else self.Watermark:SetText(text) end
	return self.Watermark
end

function Library:SetWatermarkVisibility(visible: boolean)
	if self.Watermark then self.Watermark:SetVisible(visible) end
end

function Library:AddDraggableButton(text: string, callback: ((any) -> ())?, _dpiScaled: boolean?, _icon: any?, _iconPosition: string?)
	local theme = self.Theme
	local frame = button(self.Gui, text or "Button", theme, UDim2.fromOffset(140, 38))
	frame.Position = UDim2.fromOffset(20, 70)
	local dragging, start, origin = false, nil, nil
	frame.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true; start = input.Position; origin = frame.Position
			input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
		end
	end)
	local move = UserInputService.InputChanged:Connect(function(input)
		if dragging and start and origin and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - start; frame.Position = UDim2.new(origin.X.Scale, origin.X.Offset + delta.X, origin.Y.Scale, origin.Y.Offset + delta.Y)
		end
	end)
	table.insert(self._connections, move)
	local result = {Instance = frame}
	function result:SetText(value) frame.Text = tostring(value) end
	function result:Destroy() move:Disconnect(); frame:Destroy() end
	frame.Activated:Connect(function() safeCallback(callback, result) end)
	return result
end

function Library:AddDraggableMenu(title: string)
	local theme = self.Theme
	local holder = create("Frame", {BackgroundColor3 = theme.Surface, Position = UDim2.fromOffset(40, 100), Size = UDim2.fromOffset(280, 220)}, self.Gui) :: Frame
	corner(holder, 12); outline(holder, theme.Stroke)
	local header = create("TextButton", {AutoButtonColor = false, Text = title or "Menu", Font = Enum.Font.BuilderSansBold, TextSize = 14, TextColor3 = theme.Text, TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = theme.Surface2, Size = UDim2.new(1,0,0,34)}, holder) :: TextButton
	corner(header, 12); create("UIPadding", {PaddingLeft = UDim.new(0, 12)}, header)
	local content = create("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 42), Size = UDim2.new(1,-20,1,-52)}, holder) :: Frame
	makeList(content, 6)
	local dragging, start, origin = false, nil, nil
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true; start = input.Position; origin = holder.Position
			input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end)
		end
	end)
	local move = UserInputService.InputChanged:Connect(function(input)
		if dragging and start and origin and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - start; holder.Position = UDim2.new(origin.X.Scale, origin.X.Offset + delta.X, origin.Y.Scale, origin.Y.Offset + delta.Y)
		end
	end)
	table.insert(self._connections, move)
	holder.Destroying:Connect(function() move:Disconnect() end)
	return holder, content
end

return Library
