-- Apollo V2 adapter over the Rayfield Gen2 public API.
-- Rayfield Gen2 remains a separate dependency in ../rayfield-gen2-main/src.

local ApolloV2 = {}
ApolloV2.__index = ApolloV2

local function first(info, ...)
	if type(info) ~= "table" then return nil end
	for index = 1, select("#", ...) do
		local value = info[select(index, ...)]
		if value ~= nil then return value end
	end
	return nil
end

local function normalize(firstArg, secondArg)
	if type(firstArg) == "table" then
		return firstArg, first(firstArg, "Id", "Flag")
	end
	return secondArg or {}, first(firstArg and {Id = firstArg}, "Id")
end

local function controlProps(info, id)
	local props = {
		name = first(info, "name", "Name", "Text") or tostring(id or "Option"),
		description = first(info, "description", "Description", "Tooltip"),
		icon = first(info, "icon", "Icon"),
		forgetState = first(info, "forgetState", "ForgetState"),
	}
	local flag = first(info, "flag", "Flag", "Id") or id
	if flag ~= nil then props.flag = tostring(flag) end
	return props
end

local function decorateControl(control)
	if type(control) ~= "table" then return control end
	if type(control.Set) == "function" and type(control.SetValue) ~= "function" then
		function control:SetValue(value, skipCallback)
			return self:Set(value, skipCallback)
		end
	end
	if type(control.Lock) == "function" and type(control.SetDisabled) ~= "function" then
		function control:SetDisabled(disabled)
			if disabled then self:Lock("Disabled") else self:Unlock() end
			return self
		end
	end
	return control
end

local function addNative(host, kind, properties)
	local method = host["Create" .. kind]
	local result
	if type(method) == "function" then
		result = method(host, properties)
	elseif type(host._add) == "function" then
		result = host:_add(string.lower(kind), properties)
	else
		error("Rayfield Gen2 does not expose Create" .. kind .. " on this container", 2)
	end
	return decorateControl(result)
end

local function makeControl(host, kind, firstArg, secondArg, transform)
	local info, id = normalize(firstArg, secondArg)
	local properties = controlProps(info, id)
	for key, value in pairs(transform(info, id) or {}) do
		properties[key] = value
	end
	return addNative(host, kind, properties)
end

local function decorateHost(host)
	if host._apolloV2Decorated then return host end
	host._apolloV2Decorated = true

	function host:AddGroupbox(info)
		local name = type(info) == "table" and first(info, "name", "Name", "Text") or info
		self:CreateSection({name = tostring(name or "Options")})
		return self
	end
	local function addColumnGroupbox(host, info)
		local name = type(info) == "table" and first(info, "name", "Name", "Text") or info
		local row = host._apolloGroupboxRow
		if not row then
			row = host:CreateGroup({direction = "row"})
			host._apolloGroupboxRow = row
		end
		local column = decorateHost(row:CreateGroup({direction = "column"}))
		column:CreateSection({name = tostring(name or "Options")})
		return column
	end
	function host:AddLeftGroupbox(info) return addColumnGroupbox(self, info) end
	function host:AddRightGroupbox(info) return addColumnGroupbox(self, info) end

	function host:AddLabel(text, info)
		local props = type(text) == "table" and table.clone(text) or table.clone(info or {})
		if type(text) ~= "table" then props.text = tostring(text or "") end
		props.text = props.text or props.Text or ""
		props.name = props.name or props.Name
		return addNative(self, "Text", props)
	end
	host.AddText = host.AddLabel

	function host:AddDivider(info)
		if type(info) == "string" then info = {text = info} end
		info = info or {}
		return addNative(self, "Divider", {text = first(info, "text", "Text"), spacing = info.Spacing, line = info.Line})
	end

	function host:AddButton(firstArg, secondArg)
		return makeControl(self, "Button", firstArg, secondArg, function(info)
			return {callback = first(info, "callback", "Callback", "Func")}
		end)
	end

	function host:AddToggle(firstArg, secondArg)
		return makeControl(self, "Toggle", firstArg, secondArg, function(info)
			return {value = first(info, "value", "Value", "Default") == true, callback = first(info, "callback", "Callback", "Func")}
		end)
	end
	host.AddCheckbox = host.AddToggle

	function host:AddSlider(firstArg, secondArg)
		return makeControl(self, "Slider", firstArg, secondArg, function(info)
			return {
				range = {first(info, "Min", "min") or 0, first(info, "Max", "max") or 100},
				increment = first(info, "increment", "Increment", "Step") or 1,
				value = first(info, "value", "Value", "Default") or first(info, "Min", "min") or 0,
				suffix = first(info, "suffix", "Suffix"),
				callback = first(info, "callback", "Callback", "Func"),
			}
		end)
	end

	local function dropdown(host, kind, firstArg, secondArg, multi)
		local control = makeControl(host, kind, firstArg, secondArg, function(info)
			local value = first(info, "value", "Value", "Default")
			return {
				options = first(info, "options", "Options", "Values") or {},
				value = value,
				multiSelect = multi or first(info, "multiSelect", "MultiSelect", "Multi") == true,
				placeholder = first(info, "placeholder", "Placeholder", "Text"),
				callback = first(info, "callback", "Callback", "Func"),
			}
		end)
		return control
	end
	function host:AddDropdown(firstArg, secondArg) return dropdown(self, "Dropdown", firstArg, secondArg, false) end
	function host:AddSearchDropdown(firstArg, secondArg) return dropdown(self, "Dropdown", firstArg, secondArg, false) end
	function host:AddMultiDropdown(firstArg, secondArg) return dropdown(self, "Dropdown", firstArg, secondArg, true) end
	function host:AddDisabledDropdown(firstArg, secondArg)
		local control = dropdown(self, "Dropdown", firstArg, secondArg, false)
		if control and control.Lock then control:Lock("Disabled") end
		return control
	end

	function host:AddInput(firstArg, secondArg)
		return makeControl(self, "Input", firstArg, secondArg, function(info)
			return {
				value = tostring(first(info, "value", "Value", "Default") or ""),
				placeholder = first(info, "placeholder", "Placeholder"),
				numeric = first(info, "numeric", "Numeric"),
				clearOnFocus = first(info, "clearOnFocus", "ClearOnFocus"),
				callback = first(info, "callback", "Callback", "Func"),
			}
		end)
	end

	function host:AddKeyPicker(firstArg, secondArg)
		return makeControl(self, "Keybind", firstArg, secondArg, function(info)
			return {value = first(info, "value", "Value", "Default"), hold = first(info, "hold", "Hold"), callback = first(info, "callback", "Callback", "OnKey")}
		end)
	end

	function host:AddColorPicker(firstArg, secondArg)
		return makeControl(self, "ColorPicker", firstArg, secondArg, function(info)
			return {color = first(info, "color", "Color", "Default"), alpha = first(info, "alpha", "Alpha", "Transparency"), callback = first(info, "callback", "Callback", "Func")}
		end)
	end
	host.AddColorPickerAlpha = host.AddColorPicker

	function host:AddTabbox(info)
		local layout = type(info) == "table" and first(info, "Side", "side") or nil
		local row = self:CreateGroup({direction = "row"})
		local box = {Tabs = {}, Row = row, Side = layout}
		function box:AddTab(name)
			local column = decorateHost(self.Row:CreateGroup({direction = "column"}))
			column:CreateSection({name = tostring(name or "Options")})
			table.insert(self.Tabs, column)
			return column
		end
		return box
	end

	function host:AddSubTab(name, icon, description)
		local window = self._apolloWindow
		if not window then error("AddSubTab requires a tab created by an Apollo V2 window", 2) end
		if not self._apolloSubtabHeader then
			window:CreateSection({name = tostring(self.name or "Sections")})
			self._apolloSubtabHeader = true
		end
		local child = window:AddTab({name = tostring(name or "Subtab"), icon = icon})
		child._apolloSubTabParent = self.name
		child._apolloDescription = description
		return child
	end

	return host
end

local CRIMSON = {
	WindowColor = ColorSequence.new(Color3.fromRGB(10, 10, 12), Color3.fromRGB(35, 12, 16)),
	ElementGradient = ColorSequence.new(Color3.fromRGB(19, 20, 23), Color3.fromRGB(25, 26, 29)),
	ElementStroke = Color3.fromRGB(45, 45, 50),
	TabBackground = ColorSequence.new(Color3.fromRGB(42, 25, 28), Color3.fromRGB(25, 20, 22)),
	TabStroke = ColorSequence.new(Color3.fromRGB(95, 48, 54), Color3.fromRGB(52, 38, 41)),
	SliderProgress = ColorSequence.new(Color3.fromRGB(238, 62, 72), Color3.fromRGB(190, 42, 54)),
	AccentColor = Color3.fromRGB(235, 64, 72),
	AccentStroke = Color3.fromRGB(255, 106, 112),
	DropdownHighlight = Color3.fromRGB(235, 64, 72),
}

ApolloV2.Themes = {Crimson = CRIMSON}

function ApolloV2.new(rayfield)
	if rayfield == nil and typeof(script) == "Instance" then
		local ok, provider = pcall(function()
			local libraryFolder = script.Parent.Parent.Parent
			local rayfieldFolder = libraryFolder:FindFirstChild("rayfield-gen2-main")
			local sourceFolder = rayfieldFolder and rayfieldFolder:FindFirstChild("src")
			local entry = sourceFolder
			if sourceFolder and sourceFolder:IsA("Folder") then entry = sourceFolder:FindFirstChild("init") end
			return entry and require(entry) or nil
		end)
		if ok then rayfield = provider end
	end
	if type(rayfield) ~= "table" or type(rayfield.CreateWindow) ~= "function" then
		error("ApolloV2.new expects the Rayfield Gen2 library table", 2)
	end
	return setmetatable({Rayfield = rayfield, Windows = {}}, ApolloV2)
end

function ApolloV2:CreateWindow(properties)
	if type(properties) == "string" then properties = {Name = properties} end
	properties = properties or {}
	local theme = properties.theme or properties.Theme or "Crimson"
	if type(theme) == "string" then theme = ApolloV2.Themes[theme] or theme end
	local window = self.Rayfield:CreateWindow({
		name = properties.name or properties.Name or "Oblivion",
		subtitle = properties.subtitle or properties.Subtitle or "Apollo V2",
		theme = theme,
		icon = properties.icon or properties.Icon or "moon-star",
		showName = properties.showName or properties.ShowName or "Oblivion",
		showIcon = properties.showIcon or properties.ShowIcon or "moon-star",
		profile = properties.profile or properties.Profile or "Apollo V2",
		sidebarLayout = true,
		configuration = properties.configuration or properties.Configuration,
	})
	local createTab = window.CreateTab
	function window:CreateTab(tabProperties, icon)
		if type(tabProperties) ~= "table" then tabProperties = {name = tostring(tabProperties), icon = icon} end
		local nativeTab = createTab(self, tabProperties)
		nativeTab._apolloWindow = self
		return decorateHost(nativeTab)
	end
	function window:AddTab(name, icon)
		if type(name) == "table" then return self:CreateTab(name) end
		return self:CreateTab({name = tostring(name or "Tab"), icon = icon})
	end
	function window:AddSection(name, icon)
		local info = type(name) == "table" and name or {name = tostring(name or "Section"), icon = icon}
		return self:CreateSection(info)
	end
	function window:Toggle(visible)
		if visible == nil then visible = self.hidden end
		if visible then self:Show() else self:Hide() end
		return visible
	end
	window.Destroy = window.Unload
	window.SetTheme = window.ChangeTheme
	window._apolloV2 = true

	local requestedSize = typeof(properties.Size) == "UDim2" and properties.Size or nil
	local width = tonumber(properties.Width) or (requestedSize and requestedSize.X.Offset) or 620
	local height = tonumber(properties.Height) or (requestedSize and requestedSize.Y.Offset)
	if typeof(window.size) == "UDim2" and typeof(window.main) == "Instance" then
		local camera = workspace.CurrentCamera
		local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
		width = math.clamp(width, 560, math.max(560, viewport.X - 24))
		height = height and math.clamp(height, 350, math.max(350, viewport.Y - 24)) or window.size.Y.Offset
		window.size = UDim2.fromOffset(width, height)
		-- Rayfield initializes the visible frame before returning. Keep the frame and the
		-- sizing state in sync so the first reveal uses the requested compact dimensions.
		window.main.Size = window.size
		if type(window._applyRailWidth) == "function" then window:_applyRailWidth() end
	end
	function window:SetWidth(newWidth)
		newWidth = tonumber(newWidth)
		assert(newWidth, "SetWidth expects a number")
		local camera = workspace.CurrentCamera
		local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
		local widthValue = math.clamp(newWidth, 560, math.max(560, viewport.X - 24))
		self.size = UDim2.fromOffset(widthValue, self.size.Y.Offset)
		self.main.Size = self.size
		if type(self._applyRailWidth) == "function" then self:_applyRailWidth() end
		return self
	end
	table.insert(self.Windows, window)
	return window
end

return ApolloV2
