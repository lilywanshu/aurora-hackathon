param([switch]$SmokeTest)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Net.Http

$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$base = 'http://127.0.0.1:4173'
$client = [System.Net.Http.HttpClient]::new()
$client.BaseAddress = [uri]$base
$client.Timeout = [TimeSpan]::FromSeconds(35)

function Start-AuroraRequest($Path, $Body) {
    if ($null -eq $Body) { return $client.GetAsync($Path) }
    $json = ConvertTo-Json -InputObject $Body -Depth 8 -Compress
    $content = [System.Net.Http.StringContent]::new($json, [Text.Encoding]::UTF8, 'application/json')
    return $client.PostAsync($Path, $content)
}

function Read-AuroraResponse($Task) {
    $response = $Task.GetAwaiter().GetResult()
    try {
        $data = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
        if (!$response.IsSuccessStatusCode) { throw "HTTP $([int]$response.StatusCode): $($data.error)" }
        return $data
    } finally { $response.Dispose() }
}

$window = [Windows.Window]::new()
$window.Title = 'Aurora Buddy'
$window.WindowStyle = 'None'
$window.ResizeMode = 'NoResize'
$window.AllowsTransparency = $true
$window.Background = [Windows.Media.Brushes]::Transparent
$window.Topmost = $true
$window.ShowInTaskbar = $false
$window.Width = 180
$window.Height = 176
$area = [Windows.SystemParameters]::WorkArea
$window.Left = $area.Right - $window.Width - 22
$window.Top = $area.Bottom - $window.Height - 22

$stack = [Windows.Controls.StackPanel]::new()
$window.Content = $stack
$image = [Windows.Controls.Image]::new()
$image.Width = 174
$image.Height = 160
$image.ToolTip = 'Aurora Buddy'
[void]$stack.Children.Add($image)
$image.Add_MouseLeftButtonDown({ $window.DragMove() })

$chat = [Windows.Controls.StackPanel]::new()
$chat.Background = [Windows.Media.Brushes]::White
$chat.Visibility = 'Collapsed'
[void]$stack.Children.Add($chat)
$reply = [Windows.Controls.TextBlock]::new()
$reply.TextWrapping = 'Wrap'
$reply.Margin = '8,5,8,5'
$reply.Text = '输入消息，按 Enter 发送。'
$scroll = [Windows.Controls.ScrollViewer]::new()
$scroll.MaxHeight = 105
$scroll.VerticalScrollBarVisibility = 'Auto'
$scroll.Content = $reply
[void]$chat.Children.Add($scroll)
$inputBox = [Windows.Controls.TextBox]::new()
$inputBox.Margin = '8,0,8,7'
$inputBox.MaxLength = 1000
[void]$chat.Children.Add($inputBox)

$script:companion = 'kanshan'
$script:pose = 'idle'
$script:shownAsset = ''
$script:frames = @()
$script:frameIndex = 0
$script:history = @()
$script:requests = @{}
$script:nextPoll = [datetime]::MinValue

function Update-PetImage {
    $asset = if ($script:companion -eq 'cloud') {
        if ($script:pose -eq 'sleep') { 'desktop/assets/sleep-wardrobe/cloud-classic.png' }
        else { 'desktop/assets/resting/cloud-classic.png' }
    } elseif ($script:pose -eq 'sleep') {
        'demo/assets/kanshan-sleep-curled.png'
    } else {
        $name = switch ($script:pose) {
            'hello' { 'hello' }
            'play' { 'ball' }
            'drowsy' { 'nap' }
            'thinking' { 'think-once' }
            'wander' { 'wander' }
            default { 'idle' }
        }
        "demo/assets/kanshan-$name.gif"
    }

    if ($asset -eq $script:shownAsset) { return }
    $uri = [uri](Join-Path $root $asset)
    $decoder = [Windows.Media.Imaging.BitmapDecoder]::Create($uri, 'None', 'OnLoad')
    $script:frames = $decoder.Frames
    $script:frameIndex = 0
    $image.Source = $script:frames[0]
    $script:shownAsset = $asset
}

$menu = [Windows.Controls.ContextMenu]::new()
$image.ContextMenu = $menu
function Add-PetMenuItem($Label, [scriptblock]$Handler) {
    $item = [Windows.Controls.MenuItem]::new()
    $item.Header = $Label
    $item.Add_Click($Handler)
    [void]$menu.Items.Add($item)
}

function Send-PetAction($Action) {
    if (!$script:requests.ContainsKey('action')) {
        $script:requests.action = Start-AuroraRequest '/api/pet' @{ action = $Action }
    }
}

Add-PetMenuItem '切换刘看山 / 团云' {
    $script:companion = if ($script:companion -eq 'kanshan') { 'cloud' } else { 'kanshan' }
    Update-PetImage
}
Add-PetMenuItem '喂食' { Send-PetAction 'feed' }
Add-PetMenuItem '玩耍' { Send-PetAction 'play' }
Add-PetMenuItem '打盹' { Send-PetAction 'sleep' }
Add-PetMenuItem '叫醒' { Send-PetAction 'wake' }
Add-PetMenuItem '显示 / 隐藏聊天' {
    if ($chat.Visibility -eq 'Visible') {
        $chat.Visibility = 'Collapsed'
        $window.Width = 180
        $window.Height = 176
    } else {
        $window.Width = 290
        $window.Height = 314
        $chat.Visibility = 'Visible'
        $bounds = [Windows.SystemParameters]::VirtualScreenHeight + [Windows.SystemParameters]::VirtualScreenTop
        $window.Top = [Math]::Min($window.Top, $bounds - $window.Height)
        [void]$inputBox.Focus()
    }
}
Add-PetMenuItem '打开网页版' { Start-Process "$base/" }
Add-PetMenuItem '退出' { $window.Close() }

$inputBox.Add_KeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.Key -ne 'Enter' -or $script:requests.ContainsKey('chat')) { return }
    $message = $inputBox.Text.Trim()
    if (!$message) { return }
    $eventArgs.Handled = $true
    $script:pending = @{ role = 'user'; content = $message }
    $messages = @($script:history | Select-Object -Last 8) + @($script:pending)
    $script:requests.chat = Start-AuroraRequest '/api/chat' @{
        messages = $messages
        companion = $script:companion
    }
    $inputBox.IsReadOnly = $true
    $reply.Text = '正在等待回复…'
})

Update-PetImage
$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(85)
$timer.Add_Tick({
    $script:frameIndex = ($script:frameIndex + 1) % $script:frames.Count
    $image.Source = $script:frames[$script:frameIndex]

    foreach ($key in @('poll', 'action', 'chat')) {
        $task = $script:requests[$key]
        if (!$task -or !$task.IsCompleted) { continue }
        $script:requests.Remove($key)
        try {
            $data = Read-AuroraResponse $task
            if ($key -eq 'chat') {
                $reply.Text = $data.text
                $script:history = @($script:history + @($script:pending, @{ role = 'assistant'; content = $data.text }) | Select-Object -Last 8)
                $inputBox.Clear()
            } elseif ($key -eq 'action' -or !$script:requests.ContainsKey('action')) {
                $script:pose = $data.pose
                Update-PetImage
                $image.ToolTip = 'Aurora Buddy'
            }
        } catch {
            if ($key -eq 'chat') {
                $reply.Text = '发送失败。请确认 Demo 已启动并已配置聊天模型，再按 Enter 重试。'
            } else {
                $image.ToolTip = '请先运行 node demo/server.mjs'
            }
        } finally {
            if ($key -eq 'chat') { $inputBox.IsReadOnly = $false }
        }
    }

    if ([datetime]::UtcNow -ge $script:nextPoll -and !$script:requests.ContainsKey('poll') -and !$script:requests.ContainsKey('action')) {
        $script:requests.poll = Start-AuroraRequest '/api/pet'
        $script:nextPoll = [datetime]::UtcNow.AddSeconds(1)
    }
})

if ($SmokeTest) {
    $window.Add_Loaded({
        try {
            if (!$window.IsVisible -or !$image.Source -or $menu.Items.Count -ne 8) {
                throw 'Desktop window or menu was not initialized.'
            }
            $script:companion = 'cloud'
            Update-PetImage
            $status = Read-AuroraResponse (Start-AuroraRequest '/api/status')
            $pet = Read-AuroraResponse (Start-AuroraRequest '/api/pet')
            if (!$status.localPet -or !$pet.pose) { throw 'Local pet API unavailable.' }
            Write-Output "Aurora window loaded; both companion assets decoded; local pet API OK (chatEnabled=$($status.chatEnabled))." |
                ForEach-Object { [Console]::WriteLine($_) }
        } catch { $script:smokeFailure = $_ }
        finally { $window.Close() }
    })
} else { $timer.Start() }

try {
    [void]$window.ShowDialog()
    if ($script:smokeFailure) { throw $script:smokeFailure }
} finally {
    $timer.Stop()
    $client.Dispose()
}
