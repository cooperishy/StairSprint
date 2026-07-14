# Regenerates the three leaderboard BoardGui .model.json files from
# BoardGui.template.json. Run after editing the template:
#   powershell -ExecutionPolicy Bypass -File assets/leaderboards/generate.ps1
#
# The generated SurfaceGuis are declared in default.project.json as children
# of the LeaderboardWins/LeaderboardCoins/LeaderboardBestTime parts, so the
# complete boards (background, title, five rank rows) exist in Studio without
# pressing Play. LeaderboardService only fills in names/avatars/values.

$root = $PSScriptRoot
$template = Get-Content -Raw (Join-Path $root "BoardGui.template.json")

$rowTextColor = "[0.882, 0.882, 0.91]"
$rankColors = @{
    1 = "[1, 0.843, 0]"        # gold
    2 = "[0.824, 0.824, 0.863]" # silver
    3 = "[0.804, 0.498, 0.196]" # bronze
}

function Build-Rows([string]$accent) {
    $rows = @()
    foreach ($rank in 1..5) {
        $rankColor = $rankColors[$rank]
        if (-not $rankColor) { $rankColor = $rowTextColor }
        $rows += @"
{
              "name": "Row$rank",
              "className": "Frame",
              "properties": {
                "LayoutOrder": $rank,
                "Size": { "UDim2": [[1, 0], [0.185, 0]] },
                "BackgroundColor3": [0.125, 0.133, 0.18],
                "BackgroundTransparency": 0.25,
                "BorderSizePixel": 0
              },
              "children": [
                { "name": "Corner", "className": "UICorner", "properties": { "CornerRadius": { "UDim": [0.2, 0] } } },
                {
                  "name": "Rank",
                  "className": "TextLabel",
                  "properties": {
                    "Position": { "UDim2": [[0.01, 0], [0.1, 0]] },
                    "Size": { "UDim2": [[0.09, 0], [0.8, 0]] },
                    "BackgroundTransparency": 1,
                    "Font": "FredokaOne",
                    "TextScaled": true,
                    "TextColor3": $rankColor,
                    "Text": "$rank"
                  }
                },
                {
                  "name": "Avatar",
                  "className": "ImageLabel",
                  "properties": {
                    "AnchorPoint": [0, 0.5],
                    "Position": { "UDim2": [[0.115, 0], [0.5, 0]] },
                    "Size": { "UDim2": [[0, 0], [0.82, 0]] },
                    "BackgroundColor3": [0.176, 0.184, 0.235],
                    "BackgroundTransparency": 0.3,
                    "BorderSizePixel": 0,
                    "Image": ""
                  },
                  "children": [
                    { "name": "Ratio", "className": "UIAspectRatioConstraint", "properties": { "AspectRatio": 1, "DominantAxis": "Height" } },
                    { "name": "Corner", "className": "UICorner", "properties": { "CornerRadius": { "UDim": [0.25, 0] } } }
                  ]
                },
                {
                  "name": "PlayerName",
                  "className": "TextLabel",
                  "properties": {
                    "Position": { "UDim2": [[0.26, 0], [0.12, 0]] },
                    "Size": { "UDim2": [[0.46, 0], [0.76, 0]] },
                    "BackgroundTransparency": 1,
                    "Font": "GothamBold",
                    "TextScaled": true,
                    "TextXAlignment": "Left",
                    "TextColor3": $rowTextColor,
                    "Text": "---"
                  }
                },
                {
                  "name": "Value",
                  "className": "TextLabel",
                  "properties": {
                    "AnchorPoint": [1, 0],
                    "Position": { "UDim2": [[0.98, 0], [0.12, 0]] },
                    "Size": { "UDim2": [[0.24, 0], [0.76, 0]] },
                    "BackgroundTransparency": 1,
                    "Font": "FredokaOne",
                    "TextScaled": true,
                    "TextXAlignment": "Right",
                    "TextColor3": $accent,
                    "Text": ""
                  }
                }
              ]
            }
"@
    }
    return ($rows -join ",`n            ")
}

$boards = @(
    @{ File = "LeaderboardWinsGui.model.json";     Title = [char]::ConvertFromUtf32(0x1F3C6) + " TOP WINS";   Accent = "[1, 0.784, 0.157]" },
    @{ File = "LeaderboardCoinsGui.model.json";    Title = [char]::ConvertFromUtf32(0x1FA99) + " MOST COINS"; Accent = "[1, 0.667, 0.235]" },
    @{ File = "LeaderboardBestTimeGui.model.json"; Title = [char]0x23F1 + " BEST TIMES";                      Accent = "[0.392, 0.706, 1]" }
)

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
foreach ($board in $boards) {
    $content = $template
    $content = $content.Replace("__TITLE__", $board.Title)
    $content = $content.Replace("__ROWS__", (Build-Rows $board.Accent))
    $content = $content.Replace("__ACCENT__", $board.Accent)
    # Validate before writing
    $null = $content | ConvertFrom-Json
    [System.IO.File]::WriteAllText((Join-Path $root $board.File), $content, $utf8NoBom)
    Write-Host "wrote $($board.File)"
}
