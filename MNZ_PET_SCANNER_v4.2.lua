--[[
=========================================================
                 MNZ PET SCANNER v4.2
              FINAL RESULTS | READ-ONLY
=========================================================

Uso:
1. Execute este arquivo no seu ambiente de teste autorizado.
2. O painel acompanha somente RemoteEvents já replicados
   ao cliente em ReplicatedStorage.Remotes.
3. Nenhum RemoteEvent é disparado pelo scanner.
4. Nenhum dado oculto do servidor é acessado.

Eventos observados:
- TableSpectatorReveal
- RoundUpdate
- MatchEnd
- TableStateUpdate

Resultados finais reconhecidos:
- TableSpectatorReveal com phaseSync == true e os dois
  campos finalSeatOneReward / finalSeatTwoReward.
- RoundUpdate com kind == "BluffReveal" e os dois campos
  finais acima.

Nota:
A identificação dos jogadores depende dos nomes recebidos
pelo cliente em TableStateUpdate. Se não forem recebidos,
o scanner mostra "Jogador não identificado".
=========================================================
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local VERSION = "4.2"
local MAX_HISTORY = 60
local DEDUPE_WINDOW = 12

local Closed = false
local Connections = {}
local History = {}
local Matches = {}
local TableInfo = {}
local MatchCounter = 0

local function safeString(value, fallback)
    if value == nil then
        return fallback or "?"
    end
    return tostring(value)
end

local function getTableKey(tableIndex)
    return tostring(tableIndex or "?")
end

local function getTableInfo(tableIndex)
    local key = getTableKey(tableIndex)
    if not TableInfo[key] then
        TableInfo[key] = {
            player1 = nil,
            player2 = nil,
            lastUpdate = os.clock()
        }
    end
    return TableInfo[key]
end

local function cleanPlayerName(value, fallback)
    if type(value) == "table" then
        return tostring(
            value.name
            or value.username
            or value.displayName
            or fallback
            or "Jogador não identificado"
        )
    end

    if value ~= nil then
        return tostring(value)
    end

    return fallback or "Jogador não identificado"
end

local function getRewardName(reward)
    if type(reward) ~= "table" then
        return "Recompensa não disponível"
    end

    local name = reward.brainrotName or reward.brainrotId or "Desconhecido"
    local rarity = reward.brainrotRarityName
        or reward.brainrotRarity
        or "Raridade desconhecida"
    local cps = reward.cashPerSecond
        or reward.baseCashPerSecond
        or 0

    return string.format(
        "%s | %s | %s CPS",
        tostring(name),
        tostring(rarity),
        tostring(cps)
    )
end

local function getPlayersForTable(tableIndex, data)
    local info = getTableInfo(tableIndex)

    if type(data) == "table" and type(data.players) == "table" then
        local p1 = data.players[1] or data.players["1"]
        local p2 = data.players[2] or data.players["2"]

        if p1 ~= nil then
            info.player1 = cleanPlayerName(p1, info.player1)
        end
        if p2 ~= nil then
            info.player2 = cleanPlayerName(p2, info.player2)
        end
    end

    if type(data) == "table" then
        if data.player1 ~= nil then
            info.player1 = cleanPlayerName(data.player1, info.player1)
        end
        if data.player2 ~= nil then
            info.player2 = cleanPlayerName(data.player2, info.player2)
        end
    end

    return info.player1 or "Jogador não identificado",
        info.player2 or "Jogador não identificado"
end

-- GUI
local GUI = Instance.new("ScreenGui")
GUI.Name = "MNZ_PET_SCANNER_V42"
GUI.ResetOnSpawn = false
GUI.DisplayOrder = 999
GUI.Parent = PlayerGui

local Main = Instance.new("Frame")
Main.Name = "Main"
Main.Size = UDim2.new(0, 350, 0, 420)
Main.Position = UDim2.new(0.5, -175, 0.5, -210)
Main.BackgroundColor3 = Color3.fromRGB(10, 10, 10)
Main.BorderSizePixel = 0
Main.Parent = GUI

local MainCorner = Instance.new("UICorner")
MainCorner.CornerRadius = UDim.new(0, 10)
MainCorner.Parent = Main

local MainStroke = Instance.new("UIStroke")
MainStroke.Color = Color3.fromRGB(0, 220, 90)
MainStroke.Thickness = 1.5
MainStroke.Parent = Main

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -20, 0, 30)
Title.Position = UDim2.new(0, 10, 0, 7)
Title.BackgroundTransparency = 1
Title.Text = "MNZ PET SCANNER v" .. VERSION
Title.TextColor3 = Color3.fromRGB(0, 255, 100)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 16
Title.Parent = Main

local Subtitle = Instance.new("TextLabel")
Subtitle.Size = UDim2.new(1, -20, 0, 18)
Subtitle.Position = UDim2.new(0, 10, 0, 36)
Subtitle.BackgroundTransparency = 1
Subtitle.Text = "MONITORAMENTO DE RESULTADOS FINAIS"
Subtitle.TextColor3 = Color3.fromRGB(160, 160, 160)
Subtitle.Font = Enum.Font.Gotham
Subtitle.TextSize = 9
Subtitle.Parent = Main

local Output = Instance.new("TextBox")
Output.Name = "Report"
Output.Size = UDim2.new(1, -20, 1, -120)
Output.Position = UDim2.new(0, 10, 0, 60)
Output.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
Output.TextColor3 = Color3.fromRGB(230, 230, 230)
Output.Font = Enum.Font.Code
Output.TextSize = 11
Output.TextXAlignment = Enum.TextXAlignment.Left
Output.TextYAlignment = Enum.TextYAlignment.Top
Output.TextWrapped = true
Output.MultiLine = true
Output.ClearTextOnFocus = false
Output.TextEditable = true
Output.Text = "Aguardando resultados finais..."
Output.Parent = Main

local OutputCorner = Instance.new("UICorner")
OutputCorner.CornerRadius = UDim.new(0, 6)
OutputCorner.Parent = Output

local Status = Instance.new("TextLabel")
Status.Size = UDim2.new(1, -20, 0, 16)
Status.Position = UDim2.new(0, 10, 1, -56)
Status.BackgroundTransparency = 1
Status.Text = "ATIVO | SOMENTE LEITURA"
Status.TextColor3 = Color3.fromRGB(0, 220, 90)
Status.Font = Enum.Font.Gotham
Status.TextSize = 9
Status.Parent = Main

local function createButton(name, text, x, widthScale, widthOffset)
    local button = Instance.new("TextButton")
    button.Name = name
    button.Size = UDim2.new(widthScale, widthOffset, 0, 32)
    button.Position = UDim2.new(x, 0, 1, -37)
    button.BackgroundColor3 = Color3.fromRGB(27, 27, 27)
    button.TextColor3 = Color3.fromRGB(0, 255, 100)
    button.Text = text
    button.Font = Enum.Font.GothamBold
    button.TextSize = 10
    button.Parent = Main

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 5)
    corner.Parent = button

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(0, 130, 55)
    stroke.Thickness = 1
    stroke.Parent = button

    return button
end

local CopyButton = createButton("Copy", "COPIAR", 0.03, 0.30, 0)
local ClearButton = createButton("Clear", "LIMPAR", 0.35, 0.30, 0)
local CloseButton = createButton("Close", "FECHAR", 0.67, 0.30, 0)

-- Permite arrastar o painel em dispositivos com mouse/toque.
local dragging = false
local dragInput = nil
local dragStart = nil
local startPosition = nil

local function updateDrag(input)
    local delta = input.Position - dragStart
    Main.Position = UDim2.new(
        startPosition.X.Scale,
        startPosition.X.Offset + delta.X,
        startPosition.Y.Scale,
        startPosition.Y.Offset + delta.Y
    )
end

Main.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPosition = Main.Position

        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end)

Main.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end)

game:GetService("UserInputService").InputChanged:Connect(function(input)
    if dragging and input == dragInput then
        updateDrag(input)
    end
end)

-- Histórico e deduplicação
local function refreshOutput()
    local lines = {
        "================================",
        "       MNZ PET SCANNER v" .. VERSION,
        "================================",
        ""
    }

    if #History == 0 then
        table.insert(lines, "Aguardando resultados finais...")
    else
        for i = #History, 1, -1 do
            table.insert(lines, History[i])
            table.insert(lines, "")
        end
    end

    Output.Text = table.concat(lines, "\n")
end

local function addHistory(text)
    table.insert(History, text)
    while #History > MAX_HISTORY do
        table.remove(History, 1)
    end
    refreshOutput()
end

local function makeMatchSignature(data)
    local r1 = data.finalSeatOneReward
    local r2 = data.finalSeatTwoReward

    if type(r1) ~= "table" or type(r2) ~= "table" then
        return nil
    end

    local tableKey = getTableKey(data.tableIndex)
    local runToken = data.runToken and tostring(data.runToken) or "no-token"

    return table.concat({
        tableKey,
        runToken,
        tostring(r1.brainrotId or r1.brainrotName or "?"),
        tostring(r1.cashPerSecond or r1.baseCashPerSecond or "?"),
        tostring(r2.brainrotId or r2.brainrotName or "?"),
        tostring(r2.cashPerSecond or r2.baseCashPerSecond or "?")
    }, "|")
end

local function findRecentDuplicate(tableIndex, signature)
    local now = os.clock()
    local tableKey = getTableKey(tableIndex)

    for key, match in pairs(Matches) do
        if match.tableIndex == tableKey
            and match.signature == signature
            and now - match.createdAt <= DEDUPE_WINDOW then
            return key, match
        end
    end

    return nil, nil
end

local function registerFinal(data, source)
    if type(data) ~= "table" then
        return
    end

    local signature = makeMatchSignature(data)
    if not signature then
        return
    end

    local tableKey = getTableKey(data.tableIndex)
    local duplicateKey, existing = findRecentDuplicate(data.tableIndex, signature)

    if duplicateKey and existing then
        existing.sources[source] = true
        existing.updatedAt = os.clock()
        Status.Text = "RESULTADO DA MESA " .. tableKey .. " ATUALIZADO"
        return
    end

    MatchCounter = MatchCounter + 1

    local player1, player2 = getPlayersForTable(data.tableIndex, data)

    local match = {
        id = MatchCounter,
        tableIndex = tableKey,
        signature = signature,
        createdAt = os.clock(),
        updatedAt = os.clock(),
        sources = {[source] = true},
        player1 = player1,
        player2 = player2,
        reward1 = data.finalSeatOneReward,
        reward2 = data.finalSeatTwoReward,
        winner = nil,
        winnerSeat = nil,
        reason = nil
    }

    local key = tostring(MatchCounter)
    Matches[key] = match

    addHistory(string.format(
        "PARTIDA #%d | MESA %s\n"
        .. "Origem: %s\n\n"
        .. "[ASSENTO 1] %s\n%s\n\n"
        .. "[ASSENTO 2] %s\n%s\n\n"
        .. "Aguardando confirmação do vencedor...",
        match.id,
        tableKey,
        source,
        player1,
        getRewardName(match.reward1),
        player2,
        getRewardName(match.reward2)
    ))

    Status.Text = "RESULTADO FINAL CAPTURADO | MESA " .. tableKey
end

local function updatePlayerNames(tableIndex)
    local info = getTableInfo(tableIndex)
    local tableKey = getTableKey(tableIndex)

    -- Atualiza os nomes nos resultados recentes da mesma mesa
    for _, match in pairs(Matches) do
        if match.tableIndex == tableKey then
            if info.player1 then
                match.player1 = info.player1
            end
            if info.player2 then
                match.player2 = info.player2
            end
        end
    end
end

-- Eventos recebidos do servidor
local function onSpectatorReveal(data)
    if type(data) == "table" and data.phaseSync == true then
        registerFinal(data, "TableSpectatorReveal")
    end
end

local function onRoundUpdate(data)
    if type(data) == "table" and data.kind == "BluffReveal" then
        registerFinal(data, "RoundUpdate/BluffReveal")
    end
end

local function onMatchEnd(data)
    if type(data) ~= "table" then
        return
    end

    local tableKey = getTableKey(data.tableIndex)
    local bestMatch = nil
    local newest = -math.huge
    local now = os.clock()

    for _, match in pairs(Matches) do
        if match.tableIndex == tableKey
            and now - match.createdAt <= 90
            and match.createdAt > newest then
            bestMatch = match
            newest = match.createdAt
        end
    end

    if bestMatch then
        bestMatch.winner = data.winner
        bestMatch.winnerSeat = data.winnerSeat
        bestMatch.reason = data.reason

        addHistory(string.format(
            "PARTIDA #%d | MESA %s\n"
            .. "VENCEDOR: %s\n"
            .. "ASSENTO: %s\n"
            .. "MOTIVO: %s",
            bestMatch.id,
            tableKey,
            safeString(data.winner, "Não informado"),
            safeString(data.winnerSeat, "Não informado"),
            safeString(data.reason, "Não informado")
        ))
    else
        addHistory(string.format(
            "MESA %s | PARTIDA ENCERRADA\n"
            .. "Vencedor: %s\n"
            .. "Assento: %s\n"
            .. "Motivo: %s\n"
            .. "Resultado dos pets não recebido.",
            tableKey,
            safeString(data.winner, "Não informado"),
            safeString(data.winnerSeat, "Não informado"),
            safeString(data.reason, "Não informado")
        ))
    end

    Status.Text = "PARTIDA ENCERRADA | MESA " .. tableKey
end

local function onTableStateUpdate(data)
    if type(data) ~= "table" then
        return
    end

    local info = getTableInfo(data.tableIndex)

    if data.player1 ~= nil then
        info.player1 = cleanPlayerName(data.player1)
    end
    if data.player2 ~= nil then
        info.player2 = cleanPlayerName(data.player2)
    end

    if type(data.players) == "table" then
        local p1 = data.players[1] or data.players["1"]
        local p2 = data.players[2] or data.players["2"]

        if p1 ~= nil then
            info.player1 = cleanPlayerName(p1)
        end
        if p2 ~= nil then
            info.player2 = cleanPlayerName(p2)
        end
    end

    info.lastUpdate = os.clock()
    updatePlayerNames(data.tableIndex)
end

local Handlers = {
    TableSpectatorReveal = onSpectatorReveal,
    RoundUpdate = onRoundUpdate,
    MatchEnd = onMatchEnd,
    TableStateUpdate = onTableStateUpdate
}

for eventName, handler in pairs(Handlers) do
    local remote = Remotes:FindFirstChild(eventName)

    if remote and remote:IsA("RemoteEvent") then
        local connection = remote.OnClientEvent:Connect(function(data)
            if Closed then
                return

            local ok, err = pcall(handler, data)
            if not ok then
                warn("[MNZ PET SCANNER] Erro em " .. eventName .. ": " .. tostring(err))
            end
        end)

        table.insert(Connections, connection)
    else
        warn("[MNZ PET SCANNER] RemoteEvent não encontrado: " .. eventName)
    end
end

-- Botões
CopyButton.MouseButton1Click:Connect(function()
    local copied = false

    if type(setclipboard) == "function" then
        copied = pcall(setclipboard, Output.Text)
    elseif type(toclipboard) == "function" then
        copied = pcall(toclipboard, Output.Text)
    end

    if copied then
        Status.Text = "RELATÓRIO COPIADO"
    else
        Status.Text = "TOQUE NO TEXTO PARA SELECIONAR E COPIAR"
        Output:CaptureFocus()
    end
end)

ClearButton.MouseButton1Click:Connect(function()
    History = {}
    Matches = {}
    TableInfo = {}
    MatchCounter = 0
    refreshOutput()
    Status.Text = "HISTÓRICO LIMPO"
end)

CloseButton.MouseButton1Click:Connect(function()
    if Closed then
        return
    end

    Closed = true

    for _, connection in ipairs(Connections) do
        pcall(function()
            connection:Disconnect()
        end)
    end

    GUI:Destroy()
end)

refreshOutput()
print("[MNZ PET SCANNER v" .. VERSION .. "] Iniciado em modo somente leitura.")
