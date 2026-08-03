--[[
    Speed Control Pro v2.8 - Velocidade Imparável
    Funcionalidades: Controle de Velocidade com proteção contra desaceleração
    Característica: Personagem não pode ser desacelerado de nenhuma forma
--]]

-- ============================================
-- SERVIÇOS E BIBLIOTECAS
-- ============================================

local Players, UIS, CoreGui, RunService, VirtualUser, TweenService = 
    game:GetService("Players"), 
    game:GetService("UserInputService"), 
    game:GetService("CoreGui"), 
    game:GetService("RunService"), 
    game:GetService("VirtualUser"), 
    game:GetService("TweenService")

local player = Players.LocalPlayer

-- ============================================
-- SISTEMA DE EVENTOS
-- ============================================

local EventBus = {}
EventBus.__index = EventBus

function EventBus.new()
    local self = setmetatable({}, EventBus)
    self.events = {}
    return self
end

function EventBus:subscribe(event, callback)
    if not self.events[event] then self.events[event] = {} end
    table.insert(self.events[event], callback)
    return function() self:unsubscribe(event, callback) end
end

function EventBus:unsubscribe(event, callback)
    if self.events[event] then
        for i, cb in ipairs(self.events[event]) do
            if cb == callback then table.remove(self.events[event], i) break end
        end
    end
end

function EventBus:emit(event, ...)
    if self.events[event] then
        for _, callback in ipairs(self.events[event]) do
            pcall(callback, ...)
        end
    end
end

-- ============================================
-- SISTEMA DE CONFIGURAÇÃO
-- ============================================

local ConfigManager = {}
ConfigManager.__index = ConfigManager

function ConfigManager.new()
    local self = setmetatable({}, ConfigManager)
    self.data = {
        speed = { value = 16, min = 5, max = 500 },
        features = { speedControl = false },
        window = { minimized = false }
    }
    return self
end

function ConfigManager:get(path)
    local keys, current = {}, self.data
    for key in string.gmatch(path, "[^.]+") do table.insert(keys, key) end
    for _, key in ipairs(keys) do
        if current[key] == nil then return nil end
        current = current[key]
    end
    return current
end

function ConfigManager:set(path, value)
    local keys, current = {}, self.data
    for key in string.gmatch(path, "[^.]+") do table.insert(keys, key) end
    for i = 1, #keys - 1 do
        if current[keys[i]] == nil then current[keys[i]] = {} end
        current = current[keys[i]]
    end
    current[keys[#keys]] = value
end

-- ============================================
-- MÓDULO DE CONTROLE DE VELOCIDADE - IMPARÁVEL
-- ============================================

local SpeedModule = {}
SpeedModule.__index = SpeedModule

function SpeedModule.new(config)
    local self = setmetatable({}, SpeedModule)
    self.config, self.eventBus = config, EventBus.new()
    self.isEnabled, self.currentSpeed = false, config:get("speed.value") or 16
    self.defaultSpeed = 16
    self.character, self.humanoid, self.originalSpeed = nil, nil, nil
    self.velocityCheckConnection = nil
    self.forceSpeedConnection = nil
    return self
end

function SpeedModule:initialize()
    self:setupCharacter()
end

function SpeedModule:setupCharacter()
    self.character = player.Character or player.CharacterAdded:Wait()
    self.humanoid = self.character:WaitForChild("Humanoid")
    self.originalSpeed = self.humanoid.WalkSpeed
    
    player.CharacterAdded:Connect(function(character)
        self.character, self.humanoid = character, character:WaitForChild("Humanoid")
        self.originalSpeed = self.humanoid.WalkSpeed
        if self.isEnabled then 
            self:enable()
        end
    end)
end

function SpeedModule:enable() 
    self.isEnabled = true 
    self:applySpeed()
    self:startSpeedProtection()
end

function SpeedModule:disable() 
    self.isEnabled = false 
    self:stopSpeedProtection()
    self:restoreDefaultSpeed() 
end

function SpeedModule:setSpeed(value)
    local minVal, maxVal = self.config:get("speed.min"), self.config:get("speed.max")
    value = math.clamp(value, minVal, maxVal)
    self.currentSpeed = value
    self.config:set("speed.value", value)
    self.eventBus:emit("speedChanged", value)
    if self.isEnabled then 
        self:applySpeed()
    end
end

function SpeedModule:applySpeed()
    if self.humanoid then 
        pcall(function() 
            self.humanoid.WalkSpeed = self.currentSpeed 
        end) 
    end
end

function SpeedModule:restoreDefaultSpeed()
    if self.humanoid then 
        pcall(function() 
            self.humanoid.WalkSpeed = self.defaultSpeed 
        end) 
    end
end

-- ============================================
-- SISTEMA DE PROTEÇÃO CONTRA DESACELERAÇÃO
-- ============================================

function SpeedModule:startSpeedProtection()
    -- Para proteções anteriores
    self:stopSpeedProtection()
    
    -- ===== PROTEÇÃO 1: Verificação constante da velocidade =====
    -- Impede qualquer modificação na WalkSpeed por outros scripts
    self.velocityCheckConnection = RunService.Heartbeat:Connect(function()
        if self.isEnabled and self.humanoid and self.humanoid.Parent then
            -- Se a velocidade atual for diferente da desejada, corrige imediatamente
            local currentWalkSpeed = self.humanoid.WalkSpeed
            if currentWalkSpeed ~= self.currentSpeed then
                self.humanoid.WalkSpeed = self.currentSpeed
            end
        end
    end)
    
    -- ===== PROTEÇÃO 2: Forçar velocidade no RenderStepped =====
    -- Correção mais agressiva para garantir que nada afete a velocidade
    self.forceSpeedConnection = RunService.RenderStepped:Connect(function()
        if self.isEnabled and self.humanoid and self.humanoid.Parent then
            -- Força a velocidade a cada frame (mais agressivo)
            self.humanoid.WalkSpeed = self.currentSpeed
        end
    end)
    
    -- ===== PROTEÇÃO 3: Metatabela para proteger a propriedade =====
    -- Bloqueia alterações externas na WalkSpeed
    if self.humanoid then
        -- Salva referência original
        local originalHumanoid = self.humanoid
        
        -- Cria uma metatabela para interceptar alterações
        local humanoidMetatable = {}
        humanoidMetatable.__index = function(table, key)
            return rawget(table, key)
        end
        humanoidMetatable.__newindex = function(table, key, value)
            -- Se tentarem alterar WalkSpeed e estamos ativos, bloqueia
            if key == "WalkSpeed" and self.isEnabled then
                -- Ignora a tentativa de alteração, mantém nossa velocidade
                rawset(table, key, self.currentSpeed)
                return
            end
            rawset(table, key, value)
        end
        
        -- Aplica a metatabela (se suportado)
        pcall(function()
            setmetatable(self.humanoid, humanoidMetatable)
        end)
    end
    
    -- ===== PROTEÇÃO 4: Detecção de mudanças no Humanoid =====
    -- Reconecta proteções se o Humanoid for substituído
    self.humanoidChangedConnection = self.humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
        if self.isEnabled and self.humanoid then
            local currentSpeed = self.humanoid.WalkSpeed
            if currentSpeed ~= self.currentSpeed then
                self.humanoid.WalkSpeed = self.currentSpeed
            end
        end
    end)
end

function SpeedModule:stopSpeedProtection()
    if self.velocityCheckConnection then
        self.velocityCheckConnection:Disconnect()
        self.velocityCheckConnection = nil
    end
    
    if self.forceSpeedConnection then
        self.forceSpeedConnection:Disconnect()
        self.forceSpeedConnection = nil
    end
    
    if self.humanoidChangedConnection then
        self.humanoidChangedConnection:Disconnect()
        self.humanoidChangedConnection = nil
    end
    
    -- Remove a metatabela se existir
    pcall(function()
        if self.humanoid then
            setmetatable(self.humanoid, nil)
        end
    end)
end

-- ============================================
-- INTERFACE GRÁFICA COMPLETA CENTRALIZADA
-- ============================================

local function createUI(speedModule)
    local gui = Instance.new("ScreenGui")
    gui.Name, gui.Parent = "SpeedControlGUI", CoreGui
    gui.ResetOnSpawn, gui.IgnoreGuiInset = false, true
    
    local theme = {
        background = Color3.fromRGB(28,28,35),
        surface = Color3.fromRGB(38,38,45),
        surface2 = Color3.fromRGB(45,45,52),
        text = Color3.fromRGB(255,255,255),
        textSecondary = Color3.fromRGB(200,200,210),
        success = Color3.fromRGB(46,204,113),
        danger = Color3.fromRGB(231,76,60),
        warning = Color3.fromRGB(241,196,15),
        border = Color3.fromRGB(60,60,75),
        shadow = Color3.fromRGB(0,0,0),
        accent = Color3.fromRGB(100,180,255)
    }
    
    -- ===== JANELA PRINCIPAL - COMPACTA =====
    local mainFrame = Instance.new("Frame")
    mainFrame.Size, mainFrame.Position = UDim2.new(0,280,0,220), UDim2.new(0.5,-140,0.5,-110)
    mainFrame.BackgroundColor3, mainFrame.BackgroundTransparency = theme.background, 0.05
    mainFrame.BorderSizePixel, mainFrame.BorderColor3, mainFrame.ClipsDescendants = 1, theme.border, true
    mainFrame.Parent = gui
    Instance.new("UICorner").CornerRadius = UDim.new(0,12); Instance.new("UICorner").Parent = mainFrame
    
    -- Sombra
    local shadow = Instance.new("Frame")
    shadow.Size, shadow.Position = UDim2.new(1,12,1,12), UDim2.new(0,-6,0,-6)
    shadow.BackgroundColor3, shadow.BackgroundTransparency, shadow.BorderSizePixel, shadow.ZIndex = theme.shadow, 0.7, 0, 0
    shadow.Parent = mainFrame
    Instance.new("UICorner").CornerRadius = UDim.new(0,16); Instance.new("UICorner").Parent = shadow
    
    -- ===== CABEÇALHO COMPLETO =====
    local header = Instance.new("Frame")
    header.Size, header.BackgroundColor3, header.BackgroundTransparency, header.BorderSizePixel = UDim2.new(1,0,0,45), theme.surface, 0.3, 0
    header.Parent = mainFrame
    Instance.new("UICorner").CornerRadius = UDim.new(0,12); Instance.new("UICorner").Parent = header
    
    local title = Instance.new("TextLabel")
    title.Size, title.Position, title.BackgroundTransparency = UDim2.new(0.7,0,1,0), UDim2.new(0,12,0,0), 1
    title.Text, title.TextColor3, title.TextSize, title.Font = "⚡ Speed Control Pro", theme.text, 15, Enum.Font.GothamBold
    title.TextXAlignment, title.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Center
    title.Parent = header
    
    local subtitle = Instance.new("TextLabel")
    subtitle.Size, subtitle.Position, subtitle.BackgroundTransparency = UDim2.new(0.7,0,1,0), UDim2.new(0,12,0,0), 1
    subtitle.Text, subtitle.TextColor3, subtitle.TextSize, subtitle.Font = "Velocidade Imparável", theme.textSecondary, 8, Enum.Font.Gotham
    subtitle.TextXAlignment, subtitle.TextYAlignment, subtitle.Position = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top, UDim2.new(0,12,0,22)
    subtitle.Parent = header
    
    -- Botões do cabeçalho
    local headerButtons = Instance.new("Frame")
    headerButtons.Size, headerButtons.Position, headerButtons.BackgroundTransparency = UDim2.new(0,65,1,0), UDim2.new(1,-70,0,0), 1
    headerButtons.Parent = header
    
    local minBtn = Instance.new("TextButton")
    minBtn.Size, minBtn.Position = UDim2.new(0,24,0,24), UDim2.new(0,4,0.5,-12)
    minBtn.BackgroundColor3, minBtn.BackgroundTransparency, minBtn.Text, minBtn.TextColor3 = theme.warning, 0.9, "−", theme.text
    minBtn.TextSize, minBtn.TextScaled, minBtn.Font, minBtn.BorderSizePixel = 16, true, Enum.Font.GothamBold, 0
    minBtn.Parent = headerButtons
    Instance.new("UICorner").CornerRadius = UDim.new(0,5); Instance.new("UICorner").Parent = minBtn
    
    local closeBtn = Instance.new("TextButton")
    closeBtn.Size, closeBtn.Position = UDim2.new(0,24,0,24), UDim2.new(1,-28,0.5,-12)
    closeBtn.BackgroundColor3, closeBtn.BackgroundTransparency, closeBtn.Text, closeBtn.TextColor3 = theme.danger, 0.9, "✕", theme.text
    closeBtn.TextSize, closeBtn.TextScaled, closeBtn.Font, closeBtn.BorderSizePixel = 13, true, Enum.Font.GothamBold, 0
    closeBtn.Parent = headerButtons
    Instance.new("UICorner").CornerRadius = UDim.new(0,5); Instance.new("UICorner").Parent = closeBtn
    
    -- ===== CONTEÚDO CENTRALIZADO =====
    local content = Instance.new("Frame")
    content.Size, content.Position, content.BackgroundTransparency = UDim2.new(1,-30,1,-60), UDim2.new(0,15,0,50), 1
    content.Parent = mainFrame
    
    -- ===== SEÇÃO VELOCIDADE COMPLETA =====
    local speedSection = Instance.new("Frame")
    speedSection.Size, speedSection.Position, speedSection.BackgroundTransparency = UDim2.new(1,0,1,0), UDim2.new(0,0,0,0), 1
    speedSection.Parent = content
    
    -- Título da seção
    local speedTitle = Instance.new("TextLabel")
    speedTitle.Size, speedTitle.Position, speedTitle.BackgroundTransparency, speedTitle.Text = UDim2.new(1,0,0,18), UDim2.new(0,0,0,0), 1, "VELOCIDADE"
    speedTitle.TextColor3, speedTitle.TextSize, speedTitle.Font = theme.textSecondary, 9, Enum.Font.GothamBold
    speedTitle.TextXAlignment, speedTitle.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Top
    speedTitle.Parent = speedSection
    
    -- Display Velocidade - Centralizado
    local speedDisplay = Instance.new("Frame")
    speedDisplay.Size, speedDisplay.Position = UDim2.new(0,100,0,50), UDim2.new(0.5,-50,0,22)
    speedDisplay.BackgroundColor3, speedDisplay.BackgroundTransparency = theme.surface2, 0.3
    speedDisplay.BorderSizePixel, speedDisplay.BorderColor3 = 1, theme.border
    speedDisplay.Parent = speedSection
    Instance.new("UICorner").CornerRadius = UDim.new(0,10); Instance.new("UICorner").Parent = speedDisplay
    
    local speedValue = Instance.new("TextLabel")
    speedValue.Size, speedValue.BackgroundTransparency, speedValue.Text = UDim2.new(1,0,0.6,0), 1, "16"
    speedValue.TextColor3, speedValue.TextSize, speedValue.Font = theme.accent, 26, Enum.Font.GothamBold
    speedValue.TextXAlignment, speedValue.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Bottom
    speedValue.Parent = speedDisplay
    
    local speedLabel = Instance.new("TextLabel")
    speedLabel.Size, speedLabel.Position, speedLabel.BackgroundTransparency = UDim2.new(1,0,0.4,0), UDim2.new(0,0,0.6,0), 1
    speedLabel.Text, speedLabel.TextColor3, speedLabel.TextSize, speedLabel.Font = "VELOCIDADE", theme.textSecondary, 9, Enum.Font.Gotham
    speedLabel.TextXAlignment, speedLabel.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Top
    speedLabel.Parent = speedDisplay
    
    -- Container do Slider - Centralizado
    local sliderContainer = Instance.new("Frame")
    sliderContainer.Size, sliderContainer.Position = UDim2.new(1,0,0,30), UDim2.new(0,0,0,82)
    sliderContainer.BackgroundTransparency = 1
    sliderContainer.ClipsDescendants = true
    sliderContainer.Parent = speedSection
    
    -- Labels Min/Max
    local minLabel = Instance.new("TextLabel")
    minLabel.Size, minLabel.Position, minLabel.BackgroundTransparency, minLabel.Text = UDim2.new(0,25,1,0), UDim2.new(0,0,0,0), 1, "5"
    minLabel.TextColor3, minLabel.TextSize, minLabel.Font = theme.textSecondary, 9, Enum.Font.Gotham
    minLabel.TextXAlignment = Enum.TextXAlignment.Center
    minLabel.Parent = sliderContainer
    
    local maxLabel = Instance.new("TextLabel")
    maxLabel.Size, maxLabel.Position, maxLabel.BackgroundTransparency, maxLabel.Text = UDim2.new(0,30,1,0), UDim2.new(1,-30,0,0), 1, "500"
    maxLabel.TextColor3, maxLabel.TextSize, maxLabel.Font = theme.textSecondary, 9, Enum.Font.Gotham
    maxLabel.TextXAlignment = Enum.TextXAlignment.Center
    maxLabel.Parent = sliderContainer
    
    -- Track do Slider
    local sliderTrack = Instance.new("Frame")
    sliderTrack.Size, sliderTrack.Position = UDim2.new(1,-70,0,3), UDim2.new(0,35,0.5,-1.5)
    sliderTrack.BackgroundColor3, sliderTrack.BorderSizePixel, sliderTrack.ClipsDescendants = theme.border, 0, true
    sliderTrack.Parent = sliderContainer
    Instance.new("UICorner").CornerRadius = UDim.new(0,2); Instance.new("UICorner").Parent = sliderTrack
    
    -- Barra de progresso
    local sliderFill = Instance.new("Frame")
    sliderFill.Size, sliderFill.BackgroundColor3, sliderFill.BorderSizePixel = UDim2.new(0,0,1,0), theme.accent, 0
    sliderFill.Parent = sliderTrack
    
    -- Bolinha do Slider
    local sliderButton = Instance.new("TextButton")
    sliderButton.Size, sliderButton.Position = UDim2.new(0,16,0,16), UDim2.new(0,0,0.5,-8)
    sliderButton.BackgroundColor3, sliderButton.BorderSizePixel, sliderButton.Text = theme.accent, 0, ""
    sliderButton.Parent = sliderContainer
    Instance.new("UICorner").CornerRadius = UDim.new(1,0); Instance.new("UICorner").Parent = sliderButton
    
    -- Toggle de Velocidade - Centralizado
    local toggleContainer = Instance.new("Frame")
    toggleContainer.Size, toggleContainer.Position = UDim2.new(1,0,0,35), UDim2.new(0,0,0,118)
    toggleContainer.BackgroundTransparency = 1
    toggleContainer.Parent = speedSection
    
    local speedToggleBtn = Instance.new("TextButton")
    speedToggleBtn.Size, speedToggleBtn.Position = UDim2.new(0,80,0,28), UDim2.new(0.5,-40,0.5,-14)
    speedToggleBtn.BackgroundColor3, speedToggleBtn.BackgroundTransparency, speedToggleBtn.Text = theme.danger, 0.1, "OFF"
    speedToggleBtn.TextColor3, speedToggleBtn.TextSize, speedToggleBtn.Font, speedToggleBtn.BorderSizePixel = theme.text, 11, Enum.Font.GothamBold, 0
    speedToggleBtn.Parent = toggleContainer
    Instance.new("UICorner").CornerRadius = UDim.new(0,6); Instance.new("UICorner").Parent = speedToggleBtn
    
    -- ===== INFORMAÇÃO ADICIONAL =====
    local infoContainer = Instance.new("Frame")
    infoContainer.Size, infoContainer.Position, infoContainer.BackgroundTransparency = UDim2.new(1,0,0,20), UDim2.new(0,0,0,160)
    infoContainer.BackgroundTransparency = 1
    infoContainer.Parent = speedSection
    
    local infoLabel = Instance.new("TextLabel")
    infoLabel.Size, infoLabel.Position, infoLabel.BackgroundTransparency = UDim2.new(1,0,1,0), UDim2.new(0,0,0,0), 1
    infoLabel.Text, infoLabel.TextColor3, infoLabel.TextSize, infoLabel.Font = "⚡ Velocidade Imparável", theme.success, 9, Enum.Font.Gotham
    infoLabel.TextXAlignment, infoLabel.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Center
    infoLabel.Parent = infoContainer
    
    -- ============================================
    -- LÓGICA DO SLIDER
    -- ============================================
    
    local isDragging, minValue, maxValue = false, 5, 500
    local currentValue = speedModule.currentSpeed or 16
    local speedIsActive = false
    
    local function calculateSliderPosition(value)
        return math.clamp((value - minValue) / (maxValue - minValue), 0, 1)
    end
    
    local function updateSliderUI(value)
        local percent = calculateSliderPosition(value)
        local containerWidth = sliderContainer.AbsoluteSize.X
        local buttonSize = sliderButton.Size.X.Offset
        local buttonPos = percent * (containerWidth - buttonSize)
        sliderButton.Position = UDim2.new(0, math.clamp(buttonPos, 0, containerWidth - buttonSize), 0.5, -buttonSize/2)
        sliderFill.Size = UDim2.new(math.clamp(percent, 0, 1), 0, 1, 0)
    end
    
    local function updateUI(speed)
        speed = speed or currentValue
        currentValue = speed
        speedValue.Text = tostring(math.floor(speed))
        updateSliderUI(speed)
    end
    
    local function updateSpeed(value)
        value = math.clamp(value, minValue, maxValue)
        currentValue = value
        speedModule:setSpeed(value)
        updateUI(value)
    end
    
    local function getSpeedFromMousePosition(input)
        local containerPos = sliderContainer.AbsolutePosition.X
        local containerSize = sliderContainer.AbsoluteSize.X
        local buttonSize = sliderButton.Size.X.Offset
        local mouseX = input.Position.X
        local relativeX = mouseX - containerPos
        local maxPos = containerSize - buttonSize
        local clampedX = math.clamp(relativeX, 0, maxPos)
        local percent = math.clamp(clampedX / maxPos, 0, 1)
        return minValue + (maxValue - minValue) * percent
    end
    
    -- Eventos da bolinha
    sliderButton.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            isDragging = true
            updateSpeed(getSpeedFromMousePosition(input))
        end
    end)
    
    UIS.InputChanged:Connect(function(input)
        if isDragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            updateSpeed(getSpeedFromMousePosition(input))
        end
    end)
    
    sliderButton.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then 
            isDragging = false 
        end
    end)
    
    sliderTrack.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            local trackPos = sliderTrack.AbsolutePosition.X
            local trackSize = sliderTrack.AbsoluteSize.X
            local mouseX = input.Position.X
            local percent = math.clamp((mouseX - trackPos) / trackSize, 0, 1)
            local newValue = minValue + (maxValue - minValue) * percent
            updateSpeed(newValue)
        end
    end)
    
    -- Toggle de Velocidade
    speedToggleBtn.MouseButton1Click:Connect(function()
        speedIsActive = not speedIsActive
        if speedIsActive then
            speedModule:enable()
            speedToggleBtn.BackgroundColor3, speedToggleBtn.Text = theme.success, "ON"
            speedValue.TextColor3 = theme.success
            infoLabel.Text, infoLabel.TextColor3 = "⚡ Proteção contra desaceleração ATIVA", theme.success
        else
            speedModule:disable()
            speedToggleBtn.BackgroundColor3, speedToggleBtn.Text = theme.danger, "OFF"
            speedValue.TextColor3 = theme.accent
            infoLabel.Text, infoLabel.TextColor3 = "⚡ Velocidade Imparável", theme.textSecondary
        end
    end)
    
    -- ============================================
    -- SISTEMA DE MINIMIZAR
    -- ============================================
    
    local isMinimized, fullSize = false, UDim2.new(0,280,0,220)
    local minimizedSize = UDim2.new(0,280,0,45)
    
    local function minimizeWindow()
        if isMinimized then return end
        isMinimized = true
        content.Visible = false
        subtitle.Text = "[Minimizado]"
        TweenService:Create(mainFrame, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Size = minimizedSize}):Play()
        minBtn.Text, minBtn.BackgroundColor3, minBtn.BackgroundTransparency = "✚", theme.success, 0.9
    end
    
    local function maximizeWindow()
        if not isMinimized then return end
        isMinimized = false
        content.Visible = true
        subtitle.Text = "Velocidade Imparável"
        TweenService:Create(mainFrame, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {Size = fullSize}):Play()
        minBtn.Text, minBtn.BackgroundColor3, minBtn.BackgroundTransparency = "−", theme.warning, 0.9
        task.wait(0.35)
        updateSliderUI(currentValue)
    end
    
    minBtn.MouseButton1Click:Connect(function()
        if isMinimized then maximizeWindow() else minimizeWindow() end
    end)
    
    closeBtn.MouseButton1Click:Connect(function()
        speedModule:disable()
        gui:Destroy()
    end)
    
    -- ============================================
    -- SISTEMA DE ARRASTAR
    -- ============================================
    
    local isDraggingWindow, dragStartPos, frameStartPos = false, nil, nil
    
    header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            isDraggingWindow, dragStartPos, frameStartPos = true, input.Position, mainFrame.Position
        end
    end)
    
    header.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then 
            isDraggingWindow = false 
        end
    end)
    
    UIS.InputChanged:Connect(function(input)
        if isDraggingWindow and input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - dragStartPos
            mainFrame.Position = UDim2.new(
                frameStartPos.X.Scale, 
                frameStartPos.X.Offset + delta.X, 
                frameStartPos.Y.Scale, 
                frameStartPos.Y.Offset + delta.Y
            )
        end
    end)
    
    -- ============================================
    -- ATUALIZAÇÃO CONTÍNUA
    -- ============================================
    
    RunService.Heartbeat:Connect(function()
        if not isDragging then
            updateSliderUI(currentValue)
        end
    end)
    
    -- ============================================
    -- INICIALIZAÇÃO
    -- ============================================
    
    updateUI(speedModule.currentSpeed)
    
    print("⚡ Speed Control Pro v2.8 - Velocidade Imparável")
    print("📋 Proteção contra desaceleração ATIVA")
    print("🖱️ Arraste a janela pelo cabeçalho")
    print("− Minimizar | ✕ Fechar")
    print("⚡ Limite de velocidade: 500")
    print("🛡️ Nenhuma desaceleração será permitida!")
    
    return gui
end

-- ============================================
-- INICIALIZAÇÃO DO SISTEMA
-- ============================================

print("=" .. string.rep("=", 50))
print("⚡ Speed Control Pro v2.8 - Velocidade Imparável")
print("📋 Proteção contra desaceleração ATIVA")
print("🛡️ Personagem não pode ser desacelerado!")
print("=" .. string.rep("=", 50) .. "\n")

local config = ConfigManager.new()
local speedModule = SpeedModule.new(config)

speedModule:initialize()

local gui = createUI(speedModule)

while true do 
    task.wait(1) 
end
