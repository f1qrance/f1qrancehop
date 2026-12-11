-- ============================================================
--  Fast Tween To Rares — ОТДЕЛЬНЫЙ скрипт (без Атласа)
--  Летит к редким токенам на рывке, как фича из Quater Atlas.
--  Не зависит от Атласа: никаких его проверок, конфигов и детектов.
--
--  Запуск: инжект -> выполнить этот файл.
--  Управление:
--    * кнопка "Твинт к рарам" справа — вкл/выкл полёт;
--    * кнопка "Список раров" — панель, где галками выбираешь,
--      к чему летать (список сохраняется в файл и не теряется).
-- ============================================================

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer

local STORAGE_FILE = "fasttween_rares.json"

local config = {
	enabled = true,        -- стартовое состояние
	stealMovement = true,  -- снимать контроллеры движения (Align и т.п.) на время рывка
	minDistance = 5,       -- ближе этого не летим (уже собрано)
	log = true,            -- писать в консоль (F9)
	stickers = false,      -- летать и к стикер-токенам (у которых есть "Spots")
}

local function log(...)
	if not config.log then
		return
	end

	local parts = {}

	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end

	print(string.format("[FastTween %s] %s", os.date("%X"), table.concat(parts, " ")))
end

-- ============================================================
--  Персонаж
-- ============================================================

local function getCharacter()
	return player.Character or player.CharacterAdded:Wait()
end

local function getRootPart()
	local char = getCharacter()
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
	local char = getCharacter()
	return char and char:FindFirstChild("Humanoid")
end

-- ============================================================
--  Рывок к токену (та же математика, что у Атласа:
--  длительность = дистанция / 200 секунд, линейная скорость)
-- ============================================================

local busy = false

local function flyTo(position, name)
	if busy or not config.enabled then
		return
	end

	busy = true
	task.spawn(function()
		local ok, err = pcall(function()
			local rootPart = getRootPart()
			local humanoid = getHumanoid()

			if not rootPart or not humanoid or humanoid.Health == 0 then
				return
			end

			local distance = (rootPart.Position - position).Magnitude

			if distance < config.minDistance then
				return
			end

			log("Летим к", name, string.format("(%.0f стадов)", distance))

			if config.stealMovement then
				-- Отнять управление у BSST/других скриптов на время рывка
				pcall(function()
					humanoid:MoveTo(rootPart.Position)
				end)

				for _, child in ipairs(rootPart:GetChildren()) do
					local className = child.ClassName

					-- Ровно то, что делает Atlas в stopMovement()
					if className == "AlignPosition" or className == "AlignOrientation" then
						child:Destroy()
					end
				end

				pcall(function()
					humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
				end)
			end

			local duration = math.max(distance / 200, 0.05)
			local tween = TweenService:Create(rootPart, TweenInfo.new(duration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out), { CFrame = CFrame.new(position) })

			tween:Play()
			tween.Completed:Wait()
			task.wait(distance > 200 and 0.3 or 0.1)
		end)

		if not ok then
			log("Ошибка:", tostring(err))
		end

		busy = false
	end)
end

-- ============================================================
--  Список раров: дефолты + загрузка/сохранение своего списка
-- ============================================================

-- id токена -> название (эталонный список, из него строится панель)
local defaults = {
	["1674871631"] = "Tickets",
	["1471849394"] = "Gold Egg",
	["1471850677"] = "Diamond Egg",
	["4520739302"] = "Mythic Egg",
	["1987255318"] = "Gifted Gold Egg",
	["1987257040"] = "Gifted Diamond Egg",
	["6134473023"] = "Gifted Mythic Egg",
	["2007771339"] = "Star Egg",
	["6077173317"] = "Gingerbread Bear",
	["3835877932"] = "Tropical Drink",
	["3027672238"] = "Marshmallow Bee",
	["5144657109"] = "Super Smoothie",
	["4935580111"] = "Purple Potion",
	["8055428094"] = "Loaded Dice",
	["8277781666"] = "Caustic Wax",
	["8277783113"] = "Swirled Wax",
	["8310376128"] = "Turpentine",
	["4483267595"] = "Neonberry",
	["3030569073"] = "Cloud Vial",
	["2495936060"] = "Blue Extract",
	["2495935291"] = "Red Extract",
	["2028603146"] = "Star Treat",
	["2319943273"] = "Star Jelly",
	["2529092020"] = "Magic Bean",
	["2584584968"] = "Enzymes",
	["2542899798"] = "Glitter",
	["2504978518"] = "Glue",
	["2545746569"] = "Oil",
}

-- активный список (id -> название): что реально тапаем
local rares = {}

local function loadRares()
	if type(readfile) ~= "function" then
		return false
	end

	local ok, data = pcall(readfile, STORAGE_FILE)

	if not ok or type(data) ~= "string" or data == "" then
		return false
	end

	local ok2, decoded = pcall(function()
		return HttpService:JSONDecode(data)
	end)

	if not ok2 or type(decoded) ~= "table" then
		return false
	end

	local count = 0

	for id, name in pairs(decoded) do
		if type(id) == "string" and type(name) == "string" then
			rares[id] = name
			count += 1
		end
	end

	log("Загружен свой список:", count, "шт.")
	return count > 0
end

local function saveRares()
	if type(writefile) ~= "function" then
		return
	end

	pcall(function()
		writefile(STORAGE_FILE, HttpService:JSONEncode(rares))
	end)
end

if not loadRares() then
	for id, name in pairs(defaults) do
		rares[id] = name
	end
end

-- ============================================================
--  Слежка за токенами
-- ============================================================

local function hookCollectibles(collectibles)
	collectibles.ChildAdded:Connect(function(token)
		if not config.enabled then
			return
		end

		local decal = token:FindFirstChild("FrontDecal")

		if not decal then
			return
		end

		local id = string.match(decal.Texture or "", "%d+")
		local name = id and rares[id]
		local isSticker = config.stickers and token:FindFirstChild("Spots") ~= nil

		if name or isSticker then
			if not token.Parent then -- уже собран, пока обрабатывали
				return
			end

			flyTo(token.Position, name or "Sticker")
		end
	end)

	log("Слежка за токенами запущена:", collectibles:GetFullName())
end

-- Папка Collectibles может появиться не сразу — ждём её
task.spawn(function()
	local collectibles = workspace:FindFirstChild("Collectibles")

	while not collectibles do
		task.wait(0.5)
		collectibles = workspace:FindFirstChild("Collectibles")
	end

	hookCollectibles(collectibles)
end)

-- ============================================================
--  GUI
-- ============================================================

local gui = Instance.new("ScreenGui")
gui.Name = "FastTweenGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

if not pcall(function()
	gui.Parent = game:GetService("CoreGui")
end) then
	gui.Parent = player:WaitForChild("PlayerGui")
end

local function makeCorner(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
	return corner
end

-- ------------------------------------------------------------
--  Главная кнопка вкл/выкл
-- ------------------------------------------------------------

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 200, 0, 36)
mainFrame.Position = UDim2.new(1, -215, 0, 140)
mainFrame.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
mainFrame.BackgroundTransparency = 0.25
mainFrame.BorderSizePixel = 0
mainFrame.Parent = gui
makeCorner(mainFrame, 8)

local mainButton = Instance.new("TextButton")
mainButton.Size = UDim2.new(1, -8, 1, -8)
mainButton.Position = UDim2.new(0, 4, 0, 4)
mainButton.BorderSizePixel = 0
mainButton.Font = Enum.Font.GothamBold
mainButton.TextSize = 13
mainButton.TextColor3 = Color3.new(1, 1, 1)
mainButton.AutoButtonColor = true
mainButton.Parent = mainFrame
makeCorner(mainButton, 6)

local function renderMain()
	if config.enabled then
		mainButton.Text = "Твинт к рарам: ВКЛ"
		mainButton.BackgroundColor3 = Color3.fromRGB(40, 145, 65)
	else
		mainButton.Text = "Твинт к рарам: ВЫКЛ"
		mainButton.BackgroundColor3 = Color3.fromRGB(135, 50, 50)
	end
end

renderMain()

-- (переменные для флага "просто перетаскивали" объявлены тут же,
--  присваивание происходит ниже, в makeDraggable)
local mainMoved, listMoved

mainButton.MouseButton1Click:Connect(function()
	if mainMoved and mainMoved() then
		return
	end

	config.enabled = not config.enabled
	renderMain()
	log(config.enabled and "Включено" or "Выключено")
end)

-- ------------------------------------------------------------
--  Кнопка "Список раров"
-- ------------------------------------------------------------

local listButtonFrame = Instance.new("Frame")
listButtonFrame.Size = UDim2.new(0, 200, 0, 30)
listButtonFrame.Position = UDim2.new(1, -215, 0, 182)
listButtonFrame.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
listButtonFrame.BackgroundTransparency = 0.25
listButtonFrame.BorderSizePixel = 0
listButtonFrame.Parent = gui
makeCorner(listButtonFrame, 8)

local listButton = Instance.new("TextButton")
listButton.Size = UDim2.new(1, -8, 1, -6)
listButton.Position = UDim2.new(0, 4, 0, 3)
listButton.BorderSizePixel = 0
listButton.Font = Enum.Font.GothamBold
listButton.TextSize = 13
listButton.TextColor3 = Color3.new(1, 1, 1)
listButton.BackgroundColor3 = Color3.fromRGB(50, 60, 90)
listButton.Text = "Список раров"
listButton.Parent = listButtonFrame
makeCorner(listButton, 6)

-- ------------------------------------------------------------
--  Панель со списком
-- ------------------------------------------------------------

local panel = Instance.new("Frame")
panel.Size = UDim2.new(0, 300, 0, 440)
panel.Position = UDim2.new(0.5, -150, 0.5, -210)
panel.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
panel.BackgroundTransparency = 0.1
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui
makeCorner(panel, 10)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 30)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 15
title.TextColor3 = Color3.new(1, 1, 1)
title.Text = "К чему летать"
title.Parent = panel

local closeButton = Instance.new("TextButton")
closeButton.Size = UDim2.new(0, 26, 0, 26)
closeButton.Position = UDim2.new(1, -30, 0, 3)
closeButton.BorderSizePixel = 0
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 14
closeButton.TextColor3 = Color3.new(1, 1, 1)
closeButton.BackgroundColor3 = Color3.fromRGB(135, 50, 50)
closeButton.Text = "X"
closeButton.Parent = panel
makeCorner(closeButton, 6)

local hint = Instance.new("TextLabel")
hint.Size = UDim2.new(1, -16, 0, 16)
hint.Position = UDim2.new(0, 8, 0, 32)
hint.BackgroundTransparency = 1
hint.Font = Enum.Font.Gotham
hint.TextSize = 11
hint.TextColor3 = Color3.fromRGB(170, 170, 180)
hint.TextXAlignment = Enum.TextXAlignment.Left
hint.Text = "Галка = тапаем этот токен. Список сохраняется."
hint.Parent = panel

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, -16, 1, -130)
scroll.Position = UDim2.new(0, 8, 0, 52)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 5
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new()
scroll.Parent = panel

local layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 4)
layout.Parent = scroll

local rows = {}
local customOrder = 10000

local function refreshRow(id)
	local refresh = rows[id]

	if refresh then
		refresh()
	end
end

local function addRow(order, id, name)
	if rows[id] then
		return
	end

	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 26)
	row.BackgroundColor3 = Color3.fromRGB(35, 35, 48)
	row.BorderSizePixel = 0
	row.LayoutOrder = order
	row.Parent = scroll
	makeCorner(row, 6)

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -80, 1, 0)
	label.Position = UDim2.new(0, 8, 0, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextColor3 = Color3.fromRGB(230, 230, 240)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = name ~= id and (name .. " (" .. id .. ")") or id
	label.Parent = row

	local toggle = Instance.new("TextButton")
	toggle.Size = UDim2.new(0, 62, 0, 18)
	toggle.Position = UDim2.new(1, -70, 0.5, -9)
	toggle.BorderSizePixel = 0
	toggle.Font = Enum.Font.GothamBold
	toggle.TextSize = 11
	toggle.TextColor3 = Color3.new(1, 1, 1)
	toggle.Parent = row
	makeCorner(toggle, 5)

	local function refresh()
		local on = rares[id] ~= nil

		toggle.Text = on and "ВКЛ" or "ВЫКЛ"
		toggle.BackgroundColor3 = on and Color3.fromRGB(40, 145, 65) or Color3.fromRGB(90, 90, 100)
	end

	toggle.MouseButton1Click:Connect(function()
		if rares[id] then
			rares[id] = nil
			log("Убран из списка:", name)
		else
			rares[id] = name
			log("Добавлен в список:", name)
		end

		refresh()
		saveRares()
	end)

	rows[id] = refresh
	refresh()
end

-- строки: сначала дефолты по алфавиту, потом свои добавленные
do
	local sorted = {}

	for id, name in pairs(defaults) do
		sorted[#sorted + 1] = { id = id, name = name }
	end

	table.sort(sorted, function(a, b)
		return string.lower(a.name) < string.lower(b.name)
	end)

	for i, entry in ipairs(sorted) do
		addRow(i, entry.id, entry.name)
	end

	local extra = {}

	for id, name in pairs(rares) do
		if not defaults[id] then
			extra[#extra + 1] = { id = id, name = name }
		end
	end

	table.sort(extra, function(a, b)
		return string.lower(a.name) < string.lower(b.name)
	end)

	for i, entry in ipairs(extra) do
		addRow(#sorted + i, entry.id, entry.name)
	end
end

-- ------------------------------------------------------------
--  Добавление своего id токена
-- ------------------------------------------------------------

local input = Instance.new("TextBox")
input.Size = UDim2.new(1, -124, 0, 26)
input.Position = UDim2.new(0, 8, 1, -34)
input.BackgroundColor3 = Color3.fromRGB(35, 35, 48)
input.BorderSizePixel = 0
input.Font = Enum.Font.Gotham
input.TextSize = 12
input.TextColor3 = Color3.new(1, 1, 1)
input.PlaceholderText = "id токена (только цифры)"
input.PlaceholderColor3 = Color3.fromRGB(150, 150, 160)
input.Text = ""
input.ClearTextOnFocus = false
input.Parent = panel
makeCorner(input, 6)

local addButton = Instance.new("TextButton")
addButton.Size = UDim2.new(0, 80, 0, 26)
addButton.Position = UDim2.new(1, -116, 1, -34)
addButton.BorderSizePixel = 0
addButton.Font = Enum.Font.GothamBold
addButton.TextSize = 12
addButton.TextColor3 = Color3.new(1, 1, 1)
addButton.BackgroundColor3 = Color3.fromRGB(50, 60, 90)
addButton.Text = "Добавить"
addButton.Parent = panel
makeCorner(addButton, 6)

local function addCustomId()
	local id = string.match(input.Text or "", "%d+")

	if not id then
		log("Нужен id из цифр")
		return
	end

	local name = defaults[id] or ("ID " .. id)
	local existed = rares[id] ~= nil

	rares[id] = name
	customOrder += 1
	addRow(customOrder, id, name)
	refreshRow(id)
	saveRares()
	input.Text = ""

	if not existed then
		log("Добавлен токен:", id)
	else
		log("Токен уже был в списке:", id)
	end
end

addButton.MouseButton1Click:Connect(addCustomId)

input.FocusLost:Connect(function(enterPressed)
	if enterPressed then
		addCustomId()
	end
end)

-- ------------------------------------------------------------
--  Открытие/закрытие панели
-- ------------------------------------------------------------

local function setPanelVisible(visible)
	panel.Visible = visible
end

listButton.MouseButton1Click:Connect(function()
	if listMoved and listMoved() then
		return
	end

	setPanelVisible(not panel.Visible)
end)

closeButton.MouseButton1Click:Connect(function()
	setPanelVisible(false)
end)

-- ------------------------------------------------------------
--  Перетаскивание главных кнопок
-- ------------------------------------------------------------

local function makeDraggable(handle, target)
	local dragging = false
	local dragInput, dragStart, startPos, moved = nil, nil, nil, false

	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = input.Position
			startPos = target.Position

			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
				end
			end)
		end
	end)

	handle.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			dragInput = input

			if (input.Position - dragStart).Magnitude > 6 then
				moved = true
			end
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and input == dragInput then
			local delta = input.Position - dragStart
			target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end)

	return function()
		return moved
	end
end

local mainMoved2 = makeDraggable(mainButton, mainFrame)

mainMoved = mainMoved2

local listMoved2 = makeDraggable(listButton, listButtonFrame)

listMoved = listMoved2

-- ------------------------------------------------------------
--  Старт
-- ------------------------------------------------------------

local count = 0

for _ in pairs(rares) do
	count += 1
end

log("Запущено. В списке:", count, "шт.")
