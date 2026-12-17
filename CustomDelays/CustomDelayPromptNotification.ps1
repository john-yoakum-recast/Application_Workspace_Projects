<#
.SYNOPSIS
    This script is just a custom message box that allows user notification during updates.
.DESCRIPTION
    This script will create a xaml form presented to the end user that can allow them to install now,
    or delay updates until a given time. This writes registry values in the user's profile that the
    accompanying filter script will read and then determine outcome.

    There is a base64 graphic embedded within the xaml that you may want to swap out with your own, or
    even customize the xaml form to be more your organization focused.

    You may also want to add logic that determines how many times a person can delay the install of an application.
    This is not in here today, but can be added and then logic that doesn't allow them to delay any more. Some
    other ideas on this is that if you do that, you should reset that value so that future updates will still follow
    this process.

    I just copy and paste this into an "Run Uploaded Script Action" within Application Workspace and I might add
    the filter on it as well so that it doesn't run over and over.

    This is offerred with no guarantee of support. So please evaluate the script prior to use.
#>

# Define script-level parameters
param(
    [Parameter(Mandatory=$false)]
    [string]$AppName = "Application" # Default value if not provided
)

# IMPORTANT: Add-Type MUST be below the param block for script-level parameters to work correctly.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

Function Show-DateTimePicker {
    Param(
        [Parameter(Mandatory=$true)]
        [string]$ApplicationName
    )

    $xamlDateTimePicker = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Schedule Update Time"
        Height="Auto"
        Width="400"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen"
        SizeToContent="Height">

    <Border CornerRadius="15" Background="White" BorderBrush="#FF255BE3" BorderThickness="3">
        <Grid Name="DateTimeGrid" Margin="20">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Title -->
            <TextBlock Grid.Row="0" Text="Schedule Update Time" 
                       FontSize="18" FontWeight="Bold" 
                       Foreground="#FF255BE3"
                       HorizontalAlignment="Center" 
                       Margin="0,0,0,15"/>

            <!-- Instruction -->
            <TextBlock Grid.Row="1" 
                       TextWrapping="Wrap" 
                       FontSize="13" 
                       Margin="0,0,0,15"
                       Text="Select the date and time when you would like to install the update:"/>

            <!-- Date Picker -->
            <StackPanel Grid.Row="2" Margin="0,0,0,10">
                <TextBlock Text="Date:" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,5"/>
                <DatePicker Name="UpdateDatePicker" 
                            Height="30" 
                            FontSize="13"
                            FirstDayOfWeek="Sunday"/>
            </StackPanel>

            <!-- Time Picker -->
            <StackPanel Grid.Row="3" Margin="0,0,0,15">
                <TextBlock Text="Time:" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,5"/>
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    
                    <ComboBox Name="HourComboBox" Grid.Column="0" Height="30" FontSize="13" VerticalContentAlignment="Center"/>
                    <TextBlock Grid.Column="1" Text=":" FontSize="18" FontWeight="Bold" Margin="8,0,8,0" VerticalAlignment="Center"/>
                    <ComboBox Name="MinuteComboBox" Grid.Column="2" Height="30" FontSize="13" VerticalContentAlignment="Center"/>
                    <TextBlock Grid.Column="3" Text="" FontSize="18" FontWeight="Bold" Margin="8,0,8,0" VerticalAlignment="Center"/>
                    <ComboBox Name="AMPMComboBox" Grid.Column="4" Height="30" FontSize="13" VerticalContentAlignment="Center"/>
                </Grid>
            </StackPanel>

            <!-- Buttons -->
            <StackPanel Grid.Row="4" Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,10,0,0">
                <Button Name="ConfirmButton" Content="Confirm" Width="100" Height="32" Margin="5" 
                        Background="#FF255BE3" Foreground="White" FontWeight="SemiBold" FontSize="13"/>
                <Button Name="CancelButton" Content="Cancel" Width="100" Height="32" Margin="5" 
                        Background="#FF6C757D" Foreground="White" FontWeight="SemiBold" FontSize="13"/>
            </StackPanel>
        </Grid>
    </Border>
</Window>
"@

    # Parse XAML
    $xmlDoc = [System.Xml.XmlDocument]::new()
    [void]$xmlDoc.LoadXml($xamlDateTimePicker)
    $xmlReader = [System.Xml.XmlNodeReader]::new($xmlDoc)
    $DateTimeWindow = [System.Windows.Markup.XamlReader]::Load($xmlReader)

    # Get references to controls
    $UpdateDatePicker = $DateTimeWindow.FindName("UpdateDatePicker")
    $HourComboBox = $DateTimeWindow.FindName("HourComboBox")
    $MinuteComboBox = $DateTimeWindow.FindName("MinuteComboBox")
    $AMPMComboBox = $DateTimeWindow.FindName("AMPMComboBox")
    $ConfirmButton = $DateTimeWindow.FindName("ConfirmButton")
    $CancelButton = $DateTimeWindow.FindName("CancelButton")
    $DateTimeGrid = $DateTimeWindow.FindName("DateTimeGrid")

    # Set minimum date to today
    $UpdateDatePicker.DisplayDateStart = Get-Date
    $UpdateDatePicker.SelectedDate = Get-Date

    # Populate Hour ComboBox (1-12 for 12-hour format)
    1..12 | ForEach-Object { [void]$HourComboBox.Items.Add($_.ToString("00")) }
    $HourComboBox.SelectedIndex = (Get-Date).Hour % 12
    if ($HourComboBox.SelectedIndex -eq 0) { $HourComboBox.SelectedIndex = 11 }

    # Populate Minute ComboBox (00, 15, 30, 45)
    @("00", "15", "30", "45") | ForEach-Object { [void]$MinuteComboBox.Items.Add($_) }
    $currentMinute = (Get-Date).Minute
    $MinuteComboBox.SelectedIndex = [Math]::Floor($currentMinute / 15)

    # Populate AM/PM ComboBox
    [void]$AMPMComboBox.Items.Add("AM")
    [void]$AMPMComboBox.Items.Add("PM")
    $AMPMComboBox.SelectedIndex = if ((Get-Date).Hour -ge 12) { 1 } else { 0 }

    # Enable dragging
    [void]$DateTimeGrid.Add_MouseDown({
        param($sender, $e)
        if ($e.LeftButton -eq [System.Windows.Input.MouseButtonState]::Pressed) {
            $DateTimeWindow.DragMove()
        }
    })

    # Confirm button handler
    [void]$ConfirmButton.Add_Click({
        $selectedDate = $UpdateDatePicker.SelectedDate
        $selectedHour = [int]$HourComboBox.SelectedItem
        $selectedMinute = [int]$MinuteComboBox.SelectedItem
        $selectedAMPM = $AMPMComboBox.SelectedItem

        if ($null -eq $selectedDate) {
            [System.Windows.MessageBox]::Show("Please select a date.", "Invalid Selection", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
            return
        }

        # Convert to 24-hour format
        if ($selectedAMPM -eq "PM" -and $selectedHour -ne 12) {
            $selectedHour += 12
        } elseif ($selectedAMPM -eq "AM" -and $selectedHour -eq 12) {
            $selectedHour = 0
        }

        # Create the full DateTime
        $scheduledDateTime = Get-Date -Year $selectedDate.Year -Month $selectedDate.Month -Day $selectedDate.Day -Hour $selectedHour -Minute $selectedMinute -Second 0

        # Validate that the selected time is in the future
        if ($scheduledDateTime -le (Get-Date)) {
            [System.Windows.MessageBox]::Show("The selected date and time must be in the future.", "Invalid Time", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
            return
        }

        $DateTimeWindow.DialogResult = $true
        $DateTimeWindow.Tag = $scheduledDateTime
        $DateTimeWindow.Close()
    })

    # Cancel button handler
    [void]$CancelButton.Add_Click({
        $DateTimeWindow.DialogResult = $false
        $DateTimeWindow.Close()
    })

    # Show the window
    $result = $DateTimeWindow.ShowDialog()

    if ($result -eq $true) {
        return $DateTimeWindow.Tag
    } else {
        return $null
    }
}

Function Invoke-UpdateDelaySelector {
    Param(
        [Parameter(Mandatory=$true)]
        [string]$ApplicationNameForUI # This will be used in the UI text and for registry key
    )

    # region Registry Configuration
    # Base path for application settings in HKCU
    $regBaseKey = "HKCU:\Software\UpdateDelay"
    # Create a subkey based on the specific application being configured
    $regAppKeyPath = Join-Path -Path $regBaseKey -ChildPath $ApplicationNameForUI
    # Value name to store the selected delay time
    $regValueName = "DelayUntil"
    # endregion

    # region Base64 Image Data
    $base64Logo = "iVBORw0KGgoAAAANSUhEUgAAAgAAAAIACAYAAAD0eNT6AAAACXBIWXMAABYlAAAWJQFJUiTwAAAAB3RJTUUH4wYbEisHo+r5ZgAAAAd0RVh0QXV0aG9yAKmuzEgAAAAMdEVYdERlc2NyaXB0aW9uABMJISMAAAAKdEVYdENvcHlyaWdodACsD8w6AAAADnRFWHRDcmVhdGlvbiB0aW1lADX3DwkAAAAJdEVYdFNvZnR3YXJlAF1w/zoAAAALdEVYdERpc2NsYWltZXIAt8C0jwAAAAh0RVh0V2FybmluZwDAG+aHAAAAB3RFWHRTb3VyY2UA9f+D6wAAAAh0RVh0Q29tbWVudAD2zJa/AAAABnRFWHRUaXRsZQCo7tInAAAgAElEQVR4nOzdd5hd1Xku8Pf71t77nBlJCNGbaEKdarpNE5guCSGhQRWBKa5xbpKb5Lk3l5vESW6aE8eJHcd0IdRGhQ423XRiwKYIhIRAIJqpAkkz55y91/ruHzM4xAY8mtlnzszs9/c8fvyHR+tb8tGc9e69mpgZiIiIqFi00R0gIiKi3scAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBERFRADABEREQFxABARERUQAwAREREBcQAQEREVEAMAERERAXEAEBUYGY2GMBoMzvAzHa79NJLpdF9IqLeIWbW6D4QUS/rHPjPNrPTRGRfACUzewfA41mWtSZJ8lSDu0hEdcYAQFQg69evL+21115Hmtnvi8gZIlL+zZ8xszUhhB+o6koReb0R/SSi+mMAICoGSdP0cOfcHAAtqrrz5/1wCCEA+JmZzXfO3QLgvV7pJRH1GgYAogHOzMaZ2SwA01R1zNb82RDChwDuEZFrReSnANrr0kki6nUMAEQDlJntEEKYq6rzROSgHrb1npnd5r3/jziOH86rj0TUOAwARAPPUAAnmNk3ROSUPBsOIWwAcFWapotLpdILebZNRL2LAYBogDCzwd77E5xz5wKYJCJD61jrSQALAdwsImvrVYeI6ocBgKj/0zRNj3HOzepc2T+8N4qaWRuAx0IIS1X1RhF5qzfqElE+GACI+rFarTYuiqLzRWRa537+Xmdm7Wb2MzO7WlVvEpFKI/pBRFuHAYCoHzKzPQBMBXCBiBzc6P4AHTsGRKQVwDUi8nMAaaP7RESfjQGAqB8xs50AnAFgNoATRCRqcJd+SwhhfQjheufcIhF5vNH9IaJPxwBA1D+UqtXq6XEcf0VVjwWwbaM79LuY2bMhhGXOuQUAXm50f4jov2MAIOrjOk/w+xaAqao6OO/2QwgZgExVf+tY4DyY2S8B/FBElgPYWI8aRLT1GACI+igzG+O9n6GqF6jqnnm33znwP+u9nx9CWOecm+WcO1lEtq9TrVtCCFc6534mIpvyrkFEW4cBgKiPqVQqI5xzZ0dR1CIih9ejRghhNYCVv3Hz37be+9NFZDaA4+v0tuFdADeFEJZGUfQAeLQwUcMwABD1EWY2LIRwjojMAnBUPV7JhxDeALDce78ojuMnAGS/+TNtbW27lUqliSIyF8AXVVXr0I/1AG6uVCoLmpubf553+0T0uzEAEDXYG2+80bTrrrueZGZfF5ETRKQ57xpmthnATwBc/uKLL943cuTIWhf+zN4hhFmddwmMyrtPABBCeMHMrlPVRSLyUj1qENGnYwAgapxSmqZHOudmi8gUEdkp7wJmtgnAwwAWishNAD7sRhuHmdkcAJNVdZ+8+wgAIYSHzGyBqt4qIq/VowYR/XcMAEQN0Dnwt5jZFOdc7if4hRA8gEfMbJFz7hYAG3rS3oYNG8p77LHHF81sJoBJqrpzLh39hBDCZjN7UFUXArhNRN7PuwYR/RcGAKJeZGZ7mtlFAKaLyBgRyb1G52v1K1R1Zd6v1c1sCIAvmtnFACaqainP9jtrfADgPu/9lVEU3Zp3+0TUgQGAqHds472fCuBbzrlD61EghPAegFYR+aGIrKpHjY+Z2eA0TVuiKPqaqtZlp4KZvQdgaZqml31ipwIR5YQBgKiOOp+YTwBwPoAzRST3J+YQwnsicm+tVrumVCrdgV48g9/M9jWz80TkHABjRST3HQPe+xcAzM+ybHmpVOLVw0Q5YQAgqoO1a9cmI0eOPDaEMAfAaaq6S941QggVM7tbVRd+9NFHPxk6dOgHedfoKjM71MxazGy6cy73hYLe+0xVHwOwBMANXChI1HMMAEQ5M7ODzewiEZksIsPrUcN7/5iqXtbW1nbboEGD3qpHjW6IzOwI7/35qnqOqg7Lu4CZVc3sUTO7YuPGjTduv/32PFGQqJsYAIjys4/3/hwR+YqqjqlHgRDCahFZWq1W55fL5T55wc769etLe+yxx6mqeomIHCciQ/KuEULYDOBmVb3yjTfeeHi33XbjiYJEW4kBgKiHzGyPEMJEADNF5Euq6upQ4yUzu1VEForIY3m3Xw9mtouITAohzBaRw+txwFEI4XUA13vvl8Zx/Cg+5WRDIvp0DABE3bet9/5MVZ1hZseq6tC8C5jZOwBu8N63RlH0EPrn2fn7mNlZZjZDVY+sR4EQwvMAbsiybEmSJE/XowbRQMMAQNQNWZadoqpfV9UTAGybd/tmFszsJhG57L333ntghx122Jx3jd5WrVZHxXE8U0QuEpE98m7fzELnJUfXVSqVq/vQ2giiPokBgGgr1Gq1A6IoutDMZjnndsy7fe+9F5HHzewq59wSAB/lXaPR0jQ9yjl3EYCzVHWHvNvvDAL3A/jRxo0bb+dCQaJPxwBA1DWjOxf4zanXAj/v/SpVXVKr1ZaUSqUX61GjrzCzsvf+VFU9z8y+7JzbJu8anQsFbxeR+QDuFZG2vGsQ9WcMAESfY/PmzTs1NTXNVNWZZnZYPRb4hRBeAbC0c4FfoeavzWyHEMJpInK+iBwvIlEdarxpZrd676+O4/jhvNsn6q8YAIg+xYYNG8o777zzWVEUfVNEjhKROO8anU+oN3rv/y2O48cB+Lxr9BdmtiuAaSGEbzrn6rWF8hURaQVwmYgM6DcsRF3BAED0CWZWRsdlN/MATFHVerya/khEHgghXOucuxn9c2V/XVSr1bFxHF9oZmc55/arRw0zewLA1Z3XI/folkSi/owBgAjAqlWr4vHjxx9hZi0AJovI3nnXCCFUATxsZq2qeqOIvJl3jQHCmdmXvPczVfVMVc39NEXvfUVE7jezJdVq9afNzc1v5F2DqK9jAKDCq9Vq45IkmRtCmFLHE/ye7FyMdkveV/QOVGY2uFarHRPH8SxVnYQ6bLcMIXxoZj9zzi3o3HZZy7sGUV/FAECFtWnTph2am5vP69yXProeN9mZ2dtmdsWWLVuuHTJkyAt5t18EZjYYwCkAviUiE+pU4wMzu11V/x3AQ/WoQdTXMABQEW3rvT8NwIUicoKq1mPl+Vvo2IJ2JYCHAfAXrYfa2tp2LZVK54rIHBE5qE47Btab2dIsyxYmSfJM3u0T9SUMAFQYZtZcq9W+HMfxHFU9GfV5pbxZRG4HcC2Ae7j3PH+bNm0aM2jQoHMBzKjjmQxPAViSpumycrm8rh41iBqNAYAKIU3TI51zXwVwpqrulHf7ZgYzu09EfgzgpyLyQd416L+RWq12cBRFcwHMrsdnGkLIADwhIld/9NFHS4cOHbox7xpEjcQAQAOame0pIheY2cUisns9aoQQ1njvL4+i6BoRebceNegzuSzLjnXOfdvMTlXV3G8cNLMKgHsB/LOIPACgmncNokZgAKABqVKp7BXH8UQROU9Vj6hHjSzLXurczrdARH5RjxrUZdt6788WkdkicqSIDM67QAjhAxFZmmXZ4iiKHuWOAervGABoQDGzHUMIE0VkhogcU4876M3sNQA3ee+XRVH0IHgHfZ/R3t6+Z5IkkwDMEJGj6rTAc03nlsGly5Yte7KlpSXkXYOoNzAA0IDwxhtvNO26666nAfiKmR1XpxP8NonILd77q99///2Hd9pppy1516B8VKvVkVEUTRORuao6rh41vPfPicgKEZkvIlwoSP0OAwD1d87MDvbef1NEpjjnhuVdwMxSM3vIzC5zzt0EgAN/P1Gr1Q6I4/hiANNEZLe82zezYGaPm9nlqrpSRN7PuwZRvTAAUL9Vq9UOjuN4Ojpe9+6bd/shBC8iTwJYAmC5iLyadw2qPzNLvPcTnHPnAThFRHaoQ402M7s3hHB1FEV3A+COAerzGACo3zGzfUMI56rqdAAHikg9ruhd7b1fbGbLkyR5Lu/2qSGGmtlJZjZXRE4Vkaa8C4QQ3gkh/BTAdVEU3YUC3/BIfR8DAPUbZjYkhDBLRC4UkUPqcRJcCOFDAAuyLLu88yQ4/oIMMGa2HYCJZvb7qvqFOtV423t/UxRFPwDwVD1qEPUUAwD1B6Usy45T1W+h4yCfejzxbwJwXwjhX6Iouhcc+Ae8LVu27Nzc3HwJgPNEpF5XD68LIfxYVReLyGv1qEHUXQwA1JeVsiw7yjk3E8AUEdk57wIhhDYReTCEsHjz5s03Dh06lCf4FYyZHWZmcwFMUdU961TjAQAL0XEb5Ov1qEG0tRgAqE8ys4MBzAFwVj2ezszMm9ljZrbQOXczgA1516D+w8zKAI4xs5noeMuUe9g0sy1mdr+ZLdi8efPtPFqYGo0BgPqUSqWyd+f97/NEZFQ9aoQQ1pnZ/CzLFpdKpRfrUYP6p7fffnvQjjvueGII4Wsi8mVVTepQZmMI4U4RuUxE7gMPkqIGYQCgPsHMdhSRM7z3F6vql0Qk9xohhNdE5CYA14jIz3MvQAPGpk2bdmhubp4K4AJVPURESnnXMLM3zWyp937h9ddfzxMFqdcxAFBDmdmwEMKpqnougJNEZEjeNUII7wK4PYSwqHOBHy9zoS6pVqv7RVF0joico6qH1qNGCOE5VW01s5Ui8kw9ahB9GgYAaohLL71U/vzP//xk59w8MztZVXfMu0YIoYKOq3nni8i94OEs1D1iZgeY2TkAZqpqPdakZAB+AaAVwCIReSPvGkS/iQGAep2ZjTGz3wMwvR4DPwCEEH6ZZdm/tbe3X8+V/ZQXMzvUzL4hItPr9LYqA/BzM/u+c+4W8NhpqiMGAOpNe3nvW0Tkkno8RQEdN7UBaBWRKwC8Uo8aVGyPP/54dPDBB0/q/Hd8TJ2uHq4BWNm5UPBhcNqK6oABgOqura1t91KpNElVZwL4Up2O7n01hHCDc+46LvCj3mBmO2RZdrZzbraZHe2cy33HQAjhDRFZAWCxiDwGgAsFKTcMAFRPg8xsopmdLyLH1+Psde/9+yJyi4hcA+AREankXYPo81QqlX3iOJ7SefXwIfWoEUJ4UURaASwUEd5NQblgAKB6iNM0PSqKoovNbIqq5j5XamYVM7s/hPAfzrlbRaSWdw2irWFmI8zsGwBaVHWPetQIIfzSzC5vb29fPnjw4LfrUYOKgwGA8hSlaXqIc24G6vQl2DnwPykiSzqfiH6Vdw2i7rr33nvdCSeccJyZnQfgFFXdLe8aIQQP4C4zm9/e3n7X4MGD38m7BhUDAwDlolar7R9F0TkAzlbVA+tU5nEzawVwo4isqVMNojwMqlarJ8VxfK6InCYi2+VdwMzeM7N7RGTJxo0b7xo2bNhHedeggY0BgHrk/fff32PYsGEzAMwEcICIxHnX8N6/2rmXf5mIPAve1LfVqqtlFAL2TZrwnOxjr37ez45b+PKeoaTTLZg3yA1rWvZa30vdHHA2bdq0w+DBg08yswsAnKiquf9+hBDeBnCHiFzZebQwUZcwAFB3DQLwZe/9H4jIsaqqeRcwsw+897eb2b/EccyV/d1gr8t2oQ3TNca3DNhbDPeJ4H9ib3vh037+C8ue2KaiO39fkvL5llZh3h6yEP5lY+2D296ae1Bbb/d/oPjoo4+2GzRo0GwR+bqqjq1HDTN7zczm12q1q8vl8rp61KCBhQGAtsqGDRvKe+yxxzHe+/NV9SxVrcce6M1m9oCqXikitwFoz7vGgPeENGXbYoIILlbF6VJCCQBCOzIBfl/2tX//tD+236J1X0jK5eu01DQ2VCuQOEGotW8xwwogvkrG7vLw8+OR9u5fZuCoVqtjkySZB+AcERlRjxohhKdE5GoA14vI577toWJjAKAuS9P0KOfceSIySURyX+DXeQraA2Z2nareLCJc3NQN6YtytFPMM2CKK2FneHTcN+cAC0Dw+F9uP/u7T/uz+y1de2Sk5WtdqTTKah1nz0gUA+oQqu3rIVgeVdP5z8we8Wwv/pUGGpem6RFRFM0CcLaI7J53gRBCCuBBM7uura3txiFDhryXdw3q/xgA6HeqVqsj4zi+UERaRGSfetQIIawys6tqtdqypqamDfWoMdDZ07J7GIoLRTBbgVFQACn+a8VERwDwIeB/uxH2D5/WxsjFa45wcdO1LimN/jgAAABEIc7BfAZAVpnYFbXMXbeuZdd36/33GqjMLPHeHy8iF6nqpHqckxFCaANwbwjhcufc7dwuS58UNboD1KftDGBykiRfF5G6HHBiZhvM7HoR+bGqPtfUlPt34ID34TOy7eAEp8h2+KZTHAcAqCHfW+YtwLIAqEKjZLxZ+F5i2SmjWtf9YAuSe15vGc4DmLaSiNSiKLpzw4YND+y2227nishFInKYiJTzqqGqzQDOFJHjzGwhgKtE5AnwREECAwB9CjPbEcCXzWyuiEzI8wvpYyGENwH8RFUXisg94Mr+rdcxz3/8oMGYA8FZWsJgbEF9v9pDQKhVIOoQlZpO14odvo3oslFLXl1Ufbv6n698eySfMLfS8OHDKwDmA7jHzKabWQuAL+S5o0ZEhojI18zsyyGEpVmWrXjooYeenjBhgs+rBvU/nAKgX3vrrbead9hhh5OdczMBnCgi9biidyOAn4YQFkVRdD94RW+3pGvlSKeYZREmuwh7w9Dx1P95ejIF8GlEIHECGBBC+rz5cL342qLnzx2xqnt/KwKAWq12YBzHU8xsuqrun3f7ZhbM7BdmtiJN01buGCguvgGgj31pp512utjMTheRnepRwMzuMbMr2tra7uCipO6xNbIbHC5wJcxWw1g4dMzzN+KFrhmsVu2YFnDR2GB+pLjmU8csfeWaVN5fsq7lEK4P6IYkSZ4G8GyWZbeIyCwzm6OqO+fVvoioiBxqZvsnSTLJe7+gra1t2ZAhQ/h5FQwDAI0OIcwCcIGqDs+7cTODmf1SRBYBWOCce2vIkNyvBhjw3l0tg7d1OEUifNM5nCgROi6I7QsvcEOAhRpENdK4dCjMDor99qeNXr7uB5vD2/e93nI01wdsvRDH8ZMAfuG9/wmArwM4SVWH5lVAREoicnQI4bDm5uaJWZb9KIqiewFsyasG9W0MAAVVqVT2jeP4bBGZpapfqEeNEMIaAMuzLFucJAm3jXXD2tskGTkGx25fwjwDJmsThqIKoC8OqSEgVNogLopcufnMUGs/dKgbvmLk8teuXXvOHv/Z6O71UxZF0V1m9lgIYVIIYTaACaqa22rZztMJz/DeH5Fl2S0AFrz22msP7b333r9jDoj6O64BKJiNGzcOHTJkyHQRmSMiR4lIKe8aIYRfdV7Us0hEHke+69ELw16UcQZcJIqzJcLev7Wtb2vlvQbg84hAXAwzj5ClawBZEvnq/GdnjHyp+41SW1vbbqVS6UwRuUBVj65HjRDCqwBu8N5fG8fxE/WoQX0DA0BBdN5SdgqArwI4tU4r+2sAbg0h/LDzVSK3GnXHC7K9V8yRBF9Twxg4dESonv6q9mYA+JgoxEWwLAVUHgu19EcffvRe65uXHMrTHXugvb19eJIkc0XkYlXdux41vPdrQwjXpml6dXNz8+v1qEGNxQAwwK1atSoeNWrUIZ0n+M0SkWF51zCzdgBPhBDmO+daAfBWsu54QpqyIThBE3xNgIlSgqKC/DZINiIAfEwUWmqC1aoVn6XXQ/XHm17Z8Njrf8T1AT1hZocDuMTMzqjH1cMAEEJ4wMyuUNWfiMjb9ahBjcEAMEC1trbq9OnTDzSzc0RkmoiMybtG573kj5vZMufccgCv5F2jEFZJnA7BkVHAbBNM0RJ2yf0gH6CxAaCTRAkkihGqlZchWGE+W/z89D2fzL1QsZSyLDtRVWcBODnPHQMfM7PNAO4MISxS1XtE5P28a1DvYwAYgCqVyog4jltE5FwRGS8iuS/2NLPnzWypiKzovKKXuuMFGR0inIcYUxWdr/trqM+xSH0gAADoWB8QJbAsDQY8A5XF4cOPlrxw/hgGyB4ws+1CCCcCmKOqp9TpaOG3Qwh3O+fmdx7gxYuh+jHuAhhAzGw7AJNLpdLFZnZ4Pe4eN7O3zaxVRK5S1V/k3X5hvCDbe8M50oyLxXCIOGhdnvr7IjNYWgVU1UXJQRb8eAwZfMao5Rt+NDhxNz45eTeuD+gGEXnfObd806ZN9zU3N09R1YtE5Mg8a6jqTqo6M4RwnJldn2XZFUmSPJVnDeo9DAADwzZZlk1Q1XkicpqINIlIrgVCCB+Y2T2qetW6devuGjmSR752h70lzb4NE1yCr6jiDCmjjHZ07Okvmo+PFXYu0nLzcai2HdRW86ftt2T91enb6SM8Vrh7Og/0uaJard6nqrOiKJoOYJyIaF41VHV3AN+KoujL3vtrVXWFiKzJq33qHbn9g6Det2rVqhjASWb2vc7LdM7O+7VfCKHNzG4RkW/86le/+qqI3MbBv3vSdfJFvxnfVcGPJcFUUZSxGX3jMJ8GMu9h7W1Qlwx1SWleHEVXNe9S+puRK98+sNF9689KpdKL3/nOd/4qy7J5ZvbdEMKLeddQ1TEi8h0AV3nvv93e3p77NeFUP1wD0E+Z2cHe+4tFZKJzbs961AghPNa5+vc2EXmjHjWKwF6XPayKSwCcq4JRiJDPtr6t1VfWAHweUUgUwdKqD5BnIGFhTbL5L00d8U7vd2bgWL9+fWn33Xc/3Dl3HoBzVXWbvGuEENpE5LEQwjXOuRXgiYJ9HqcA+hkz2ymEME9ELo6iaGQ9aoQQ1gOYr6pXAthQjxqFcK+UarvjbOfwBy7CEb8+t5/Lpj6bBVhaA8Q5F8UHw2cHl7ycPmrxK//kos13Pj99PP/f64bOU/0efPzxxx89+OCDbxCRb5vZiXmuE+q8eniCqh4B4Mw0Tf81juOH8mqf8sc3AP3Eli1bdmlubj7FzC4UkWPynM/7mPf+dRG51Xt/TRzHj+TdflG88YQ07botjobgQhOcpc0YhHY0/lik/vAG4DeIOkhShq+0vW/A4hBs/i47Dn/y/glFnzjpse299zPQsWPgkHqcCGpmb5rZIlVdBOBpFGOJa7/CANDHmdmQEMJpnYf4nCgiub+6896/a2a3A1jknLtPRHg4SzfVXpRDohizxTBN4i5e09tb+mEA6CCQOIaZASGsBrA0q8mSNTN2Xd3onvV31Wp1dBRFZ4tIi6oeUo8aZvYsgGVpmi5PkuS5etSg7uEUQN/lzOxEM7tARE5R1e3zLhBCSM3szizLriyVSvcA2Jh3jaJoe1p2Lw3G3M7Bf3+J0Lhregcc65wWUGgUjwk+/TNN5LSxyzbMlw8/WvLcReM/aHQP+6tSqfQCgL+r1Wq3qOqszv/slWcNEdnfzMZEUTTZzBa3t7cvam5ufjPPGtQ93AXQB5nZ/iGEf0DHPPzMvAd/M/Nm9nPv/e+3t7dfUCqVVoKDf7fYBilna2Va0xBcozH+WhPsL0DHUz8H/3xZQEirACRySelIiUv/ZNsOvXrMig2nDL9mfe6vsIskSZJnV65c+X9EZFYIYUEI4d082xeRSFUPBfD35XL5WjNrMbPBedagrccpgD6k83Xc1M7XcQfXo0YI4VkAK0RkqYg8X48aRWCPSNlvh6NdgjkmmKxl7NDnD/Lpt1MAn67jWOEIvlJ9HeKXq8fC51qGP269v79ioBnkvT9DVWea2Un12DHgvX9fVW/z3i/68MMPH9x+++035V2DfjcGgD6gvb19j3K5fDaAFgBHiEiSdw0zewnAsizLVsRx/Av07aGqT6u9JAdEgvNgOFsTjADQs2t6e8sACwAAfn2scPApYPYsvLWWs9riX8wakfue96Ixs11DCKeKyEwROb5OV4dvEJFbASwWkfvzbp8+H9cANFbJez/9E0f35n52t5m1mdli7/2VcRw/Hscxt1F11xuyfboFX4kU8yAYqwkUGfiqv5E6jxUWVUiU7B+sNrqSxBPHLnv1io0fRNe9eQmPFe4uEXnTOXeNmd0BYFII4ZuqekCeNVR1OICvhRBON7OVInKFiHChYC/hGoDGcGmaHmdmV6nqZap6XN6Dv5lVQgh3eO9nqeo3O7f1cfDvjvVSylbLJF/BwijG3+kgjFfpPLufg3/fEAIsrUJVYy01HwF13x86LFswtvXl42Qqv+d6QkTeEJEfp2l6TgjhuyGE1/Ouoap7qeofAFjqvf+9tra2XfOuQb+Nvxi9qLW1VdM0PdzM/sE5t7Bza1/eA39mZg8C+EMRmR1F0Y0o5knzPdcqmr4oR4WA70mCK10TThWFog0c+PsoCx5WbYc61xSVm6dB4kWjZr76dyNXvsZjhXuoVCqtUdU/FpEZWZZdZWa5nw4qIvuLyD83NTVd472ftWnTptx3P9F/4RqAXlKtVveL43g2gBZVHVePGt77ZwEs7LyYY209ahRFdZ3sFzvMEcMMiTAagv4xz/95BuIagM8jAnExQkhhwJMIsihseWfxmnkH81jrHjKzwd77Cao6R0TOEJF6rOjfGEK4M4SwIIqiO8AHmdxxDUCddV7ROyOO44sAHKiqLu8aIYS3AFyrqtdwZX/PvH2fDNpxd5wbR/gmDAdLDO33A39RmcGyGkQV6uIvBGQHuCE7Tx63/NUfbBPk5kdbhvPAq24Skc1RFN0M4Ge1Wm1iFEVfVdXjci6zrapOF5Hjsyy73cz+LY7jJ3KuUWgMAHViZsO89yc65y4GcIKq1uOozXfM7A5VvRrAPeAw1W32lDRjGxyzw164BDFO1wTNaF8BRioAACAASURBVEffOcWPui8EWKhCXRRLUj7OV8JBH6qtGLvoxctXb9r4uH31MO6I6b6PkiRZBOAB7/1sADNUdbyI5Da2iMhOURTNCyEcF0K4VkRaOx90+H3XQ5wCyN+gLMuOV9WZInKqiOyYdwEz+wDAvQAWbdy48c5hw4Z9lHeN4hBJX8bhkWCWCc7WBHvCY2AO/EWbAvgMEpcAAXyarjWgNYR02drpez/V6H4NBLVa7aAoiqaLyNkikvtUp5mFEMITqroUwA0isi7vGkXCNwA5MrNjzGyuc+5MEdm9Du1nAO4HMB/AnSLy5rBhw/IuUxiVF2VE7DDbCVoEGC8OQAV8rhjgLK0ConBxMjL49E+dRaeOXf7mQrHq4uem7/2rRvevP0uS5CkAz6VpemsURS1m1qKqu+XVvoioc+5wM9vfzCZnWbY4iqIVIsLroruBuwDysVeWZX9vZtep6iV1GvyfCyH8AYCZInKtiPAs7W5atUxiv07OSxRLRPB/NcZ4AB1P/Rz8i8ECrFaBGCKJS4eJw9+ai5aOXf7a2VOntvJ7sWfSzm3Hf1qtVltCCEvNLNd3aiLSpKrHRVH0XTNbmGXZGXm2XxScAuiBtra23Uql0lQRubBeR/ea2SsAVgK4UkRW1aNGcUicvYgvOuCrcJgsZQxCiuKcicgpgM8kUQyJS8gqW96H98tMs8tfOGcEF5zloPNG0ykAviIiR9djPVQI4QMRWZFl2VVxHP8cxfmt7hFOAXSDmQ0LIUwsl8tzROQ4ESnXocabAG4BcJ2IPAjuPO8Re1kOtIDzVNAiJQyHga/76dcsS2FZBhdF25m6r5qX48e0vroENb949Zx91jS6f/2ZiGxyzi1oa2u7p1QqnWNmM8zsCFXN7U2Lqg4DcFEURSeGEJZlWbYkSZJf5tX+QMU3AFth7dq1yT777HOKql4EYEKdLsmoisgtInIlgJ+JSFveNYpkyyrZudyMuSqYK4YDEaHj2aCI/+z5BqBrRCBRDEtrwcweV+iVm9MPWl+ZdQBvzMyBmY0KIbSIyAWqum89aoQQVonIkmq1uqBcLr9SjxoDAQNAF5nZgWb2LRE5R0RyX3lnZsHMHjez7znnbgPAlf09YGslEcHpweGPoPiixnCFP7qXAWDrqINEMRBCu/nsbvPhH1fjkQetpaXI/4pyU6vVxkdR9Hud36m5n/j3ie/UHzjnVgLYkneN/o4B4Hcws3EApprZHFUdXYf2vZk9LSLLRWQxgJfzrlEoqyROIxzhYpwnDtOkhO37/DW9vYUBoFskiqFxCb7S/isYFphi0erswacYBHLhzOy0EML5qjqhHkEghNAG4NbOEwXvB/Bh3jX6K64B+AxmtmOWZXOiKDq386a+3FcGhxCeE5HrOw+2eDrv9ovGXpYDfRkzIsU5kmAkDAAnUKiHLEvhfQaJkp0Rwv80CyeNcV9sHbHgxWXr5u7Hfeg940XkVufco977U0VkJoDjVXVIXgVUtRnAdBE5JoTwE+/91XEcP5BX+/0ZA8CnMLPdAfw/59w5ItIsIrm2H0L4FYBWEVkoIk+Az6c9svkp2bE0BLOdYI4qDpYEDimK/bqf8tV57TBUoVFySMiq45PBg84cu2zDNVFqK56ZtSfXB/TMe865RWZ2XwjhdO/9V5xzX8yzgIjsKiIXmNnRWZb97yiKrs+z/f6IAeA3mFnZzP5UVc/Le+A3s3YAt4vID0XkAfB63h6xtZJ4h1Oat8G3xeF4iZAgBa8MofoJHecHqIsSRPExwcIhqfnT91306vdeXrPuUfuLCb7RXezPROQN59yVlUrlLgBzReQrqrpPnjWcc2NCCN9N0/SNOI4fy7Pt/oYHXvwGEfkSgKl5tmlm7d77e9I0/YaIXCgi94CDf/e1iqYvyxHm8H3ncKU24WQBElQB8OuXeoH5rCMIaDQoKjVNK5eixWPGj/jbkUt57XAeyuXyK865v/bet4QQfhBCeDXP9lV1XxGZt2HDhty3cPcnfAPwCffee6875phjjnDO7ZRXmyGER0VkgXPuZufchrzaLarqCzI6PgSzXUCLxhgNBef5qTE6bxvs2DaYDEfAH8c++/KY5a8sDFt08Zp5w3ntcA/Fcfy4mT0rIjeEEGYDmKSqO+TRtqoevtNOO+0NYHUe7fVHDACfMGHChHIIYVcR6fGVvSGEl83sKufcQnBlf4/ZahkcFLPiGJeI4RApQ7m6n/oCMwM61wdIXDoEaW2cNuGsMUtf+Y8XflVbbt8eORCvluo1IlIBcLeIPOK9XwHg6wBOVdUejV8iso2qbptLJ/spTgF8gpkpgEREuv3/Swjh3RDC1VmWTXPO/TU4+PfMKonTNXIsmnG1xvihlnGoRFBUUczDfKjvCgGWpnAuKrmm8rEictXo3cqX7bv81UPlUuS7oKiARKQtiqJbRWSm9/5/eO+fNrOeTPppHMc9ftjrzxgAflu3hhXv/QchhOWd9wJcnCTJL/LuWKFcKpKuli9YGX/rYiyVEs4Rh4jz/NS3Wef6gCo0jksuKc8ruWjRmIM3XDr+ulfGNrp3A4GIbIrj+IeqOt3M/sZ7/yzPs+keTgH0UAhhs4jcD2CxiPyU11LmYI3sgwvQog7niuEQicAzvKh/sY4ggODh4tKoYPi/VnanjV254bpQtetfmLknb/PsIRFZIyJ/mabpLWZ2rqpOzXvHwEDHANADZhYAzAfwHefc243uT39nj8mQsD2mIMLX1eFQ9/G2Ps6gUn9lhlCrQDRySNzRlsmBmtiZo5duuEyfe/S25/9yOncD9UzovP3vl1mW3Q3gMlXdo9Gd6i84BdAzmYisEhEO/j2w9jZJ0jVyrO2I/9AEP3RNOFqkc1sfD/OhAcBCBktrUJFBWiqdobHMxwFH/evoxesOlVZ+D+cgdc79HMB7je5If8I3AD0jAOJGd6I/S9fJF0aMxUwxnCslDEcA0N7oXhHVgRnMp4DPoHE8FA5fA+T4MfbKklErKkvXTBv9QqO72M+VwIfarcIAQA2x5XnZpZxgbiSYKcAhSNDxqp9reWjAM1hag4hCk2RsSGv/R23waaNbN1yXIWpd17Lru43uIRUD0xL1rvVSytbKtHIJKwX4f5LgECg4+FPhmAVYrQpRjV0cH62Kf0o0u2b0kldOlEsv5bZBqjsGAOoVra2itk4ONY8fuAjXuDKO1ggRUnBbHxWb97CsBnWurEn5TI2j1jEHffXvxi5+dVyju0YDG6cAqO6qa2VsyxFoMcNsSTASAUCl0b0i6kPMYN4D3kPjZHuI/kmQ2qnjWl9f4EO6/IUZe7/S6C7SwMMAQPXzn7Kz3wHnxDHOM+BQKcHxBD+iz2dpDRCFxslBAdUxzsUTxyx7/ZrKlvSG9efv/WGj+0cDB6cAKHcbHpFytkZOD7vgClH8s8Y4QgQOFXDwJ+oK67x2WF1J4+QEdfKjpm2iH49buubYqa2t/N6mXPAfEuVInK2Rw3ffCd/VEq7VMiaqIkENnOcn6gbzGULHQsEmTZrOtXjQgufl6O+MWbh6/0b3jfo/TgFQPtbLaG9okQTTVXEAHIDNje4U0UBgsKzj/AAXl/YKkv2Z6OBTRy9/dWFV4pXrp+36aqN7SP0TAwD1iG2QYSHFDFXMU8UhEnc+8fOaXqJ8fXyssHNAnBymaXVsE/yZoxe/dM1Hmz5Y+eYlh/IILdoqnAKgbrn0UpF0jRxrKa4WxfckxpECJKiAx/cS1ZF5D6vVoOoGuSj+ssbRFcO23fHK0cvfPLTRfaP+hW8AaKvVXpYD//x8nKcRZmuCXVADUG10r4iKpGPboPkAjeIyXDRTKu1Hj12y4apqXFv80rQRLza6h9T3MQBQl9lzsiea0BIFzNEEB0HBc/uJGspgWQZ4D1dq2tvS6l8klpw+bsXr1yKk1z83fe9fNbqH1HcxANDv9O5DMnjYbjhbBuFiCThSS0iQAeBFpkR9gxmsY32AOhcdbbXagYibzhi1eN1Vu7zw6s33/8UE7sOh38I1APTZ7hVnz8tR2+6CH2mEyzTBsaJIkILz/ER90MfrA0R1kEbxpKjUfM27B4z851HLXzqA9wvQb2IAoN92qYi9JAeEffGXVsaiaBDmiKGMdnTs5+dhPkR9mMGCR6hsgTo3VEvN33ZSXjzmwK/+yZglL41sdO+o7+AUAP037c/JnsmFmKaCGWI4TMpQruwn6p9CWgEyB01K40Ot+pfqyqeNXf7awmpau+mlmfu+3ej+UWPxDQABAOwpabY1MqNUxtUS8DficIQoFO3g4E/Ub0nHscLVdqhqSVx0AkS+VyqVLx+59KWJje4dNRbfABRdq6gdgsN9M77uHFq0GU2oAag1umNElCfzHbsF1LnBiJPJLoQvjmvdMD/z6fw1M/d9ptH9o97HAFBg1edlZPwFzDbBnKiMEQgA2hrdKyKqH/t1EHBxsgNE/kgrdtqYZRuukmpY9Pycvd5qdA+p93AKoKDSl+SwqIQfi+JSV8IIpOC2PqLCMFhahWU1uHLzeFH315bo7x2w4KnmRveMeg8DQBG1iqrgNFfGBImgqIHz/ERFFAIsrcAlpSYoJrSVBu3a6C5R72EAKCA7BJEAQ+HBa3qJCBY8xBC5ShQ3ui/UexgAikoQuJ+fiP6LGSJ+KxQJA0ABvfIaRPjJExEVGoeBAtp7H8ACeCwoEVGBMQAUlTEAEBEVGQMAERFRATEAFJWCnz4RUYFxCCigDW9CkEG53peIqLgYAIiIiAqIAaCo+MkTERUah4Ei2gP85ImICo63ARbQHo3uABERNRyfA4mIiAqIAaCA3nwbYuBBQERERcYAUFQ8CZCIqNAYAIiIiAqIAaCAdmt0B4iIqOEYAApKFMJJACKi4mIAICIiKiAGACIiogJiACigtyKI9/zsiYiKjINAQfGDJyIqNh4FXEA7A4BrdC+IiKiR+CBIRERUQAwAREREBcQAUEDvRBALEFije0JERI3CAFBUvAuAiKjQGAAKaKdGd4CIiBqOAaCg+PhPRFRsDADFxQxARFRgDABFxU+eiKjQOAwQEREVEANAEe0IGKcAiIgKjQGggN59HwKDMAIQERUXAwAREVEBMQAQEREVEANAAW3f8V+cACAiKjAGgKIKDABEREXGAEBERFRADABF9CFE+MkTERUahwEiIqICYgAoou14EBARUdExABQXAwARUYExABARERUQA0ABbfwIAg+BNbonRETUKAwAREREBcQAUFQKrgIgIiowBoACGgYgGId/IqIiYwAoomHg0z8RUcExABQUP3giomLjOFBAGz+CgO8AiIgKjQGgoDj6ExEVGwMAERFRATEAFNC2AEz4EoCIqMgYAIpoWwCBAYCIqMgYAArow01cBEhEVHQMAERERAXEAEBERFRADAAFNBSA8JMnIio0DgNEREQFxABARERUQAwABWSbIeBtgEREhcYAQEREVEAMAEW0DWCBnz0RUZFxECAiIiogBoCi4l0ARESFxgBARERUQAwABbRpC4SP/0RExcYAUFRMAEREhcYAUEBDhgDmGQEK63PWf5gKz4ggKggGgKLiJ19IArjP+99d6rw4B6gCsF7qFRE1AoeBolI+5RWKACgD3vARDOs/68eyxK8XdU9oVIYm5d7rHxH1OgaAAtrcBkFgACgEARADKAGW4vUg+MfNFdzxWT++rmXku6HW9hd+8/uXB7P3JClDXAQuGiEaeBgAisrAN7wDXQQgASzDe1kFS3wN8+L1+Nuh4+2Dz/tjq1v2WbOlufotzdJLLE1vCd5vkaQEcZ87e0BE/UzU6A4QUc4EQBNg7ajBcGcQLIgEP8He9iH27VoTr5wxsgZg5ajW9x6VqHKWpZXzVPQoiUuwtFrP3hNRL2EAKKAhAALPAhx4Pn7dr0Co4GkJ+HcobnR721vdbXJNy/ZvAPjRuAUv3uFLpVkuVC/WUvNwy2qw4AHjaySi/ooBoKA49zOACDp+kwUIHm+hgiVi+DcZaS/lVeK5ufutA/BX45a/9lNfq/wRYBM1ipsRPMwHcD6JqP/hOEDUn3XO84cM74cqWkOK83U//GGeg/8nPXfOHv/5kQ/zguGSrFa5J2ShIkkJolwfQNTf8A1AAW1SyCBAmP76MQVQAkIFVWS4V4DrkOC2aPjnL/D7pNYz795tm6YhXzIvyYfmH5xxw1GvdOXPvd4yvAJg4agFrzxkJT8t1GpzJHIHSxTB0hqnBYj6CQYAov5EACTomOev4hkBLmvPsLJ5lL3R1SZWTV8Vr6lumtgcNX/NPI4AQjxE9Ikbz3rwCphcf9ZNX9rclXbWzN1rPYB/Grt0w0+ChDkadK4m5d3NZzCfMQgQ9XEMAEXG7+f+4+MFfgCCxwZkWJa14cpknD3X3MUmLr30Ujnkl18+NFa9qBwlLYmWh9VCDQBQ0vg4WPYFWDjlpjMe+FGl/OajLStbQlfaff7c4aumtuLPnserd4fQ9nWLSidrXBqCkMGyrBt/WSLqDQwABTQYgPFkl/7j4/38VbzrA34KjwXRRtydHGZdHl1vPOuhUYfLqS3i3IxI3XgVRXvWButMgVnIEGs8GE7mmGZHN4U9lt4w5b7WKTec8FRX2l/ZggDsedeoRS/8QsVNDB7zRORoKZXLVqsB1qUsQUS9iAGgiAaDmwD7A0HHPH8NNbTjLnG4xlVwt4y197vaxE2T7t4pIJrmNJqtcIc7jRJvGbKQ/tbPpiGFQBBpPCKE7E9EkpNvmPTg0s1xWDhn5XFd2kq4Ztbo9wDMH7XiV/erZdM0TedKqXwgsgyW1br8Vyei+uM6MKK+RtExz18GLMVz5vH7EnC+7GnLtmrwn/zIqdDStbGL/zF2yZdEJElDDeFznsYNhjTUYIIokuhw5/RvBntpvX7yz6bj0q6HxjXTdn559bTdv2upn+XbNn/PQrpRS00dxwoLsydRX8AAUFD8Cu6DPrGf32p4M7Tj+7UKproR9h8ywt7pajM/mfyf42486+Hvi9jictR0qooblIYavPkudyVYQBpSONHS4HjQsZFEV9701P1XrJz0s8O25q/0/LnDV73wzBV/lKXZLF9rvy34rF3ihMcKE/UBnAIoKiaAviXq+I+14QMDbg+Gq6ORdldpK5q4ddrDe2aZtQA4L3HxAQJBzVd/Pc/fHd48KlkFkYuHAPFX4LNjbj7rkesC2peedeOJa7rShv3VXxmA2w9aue7xWnDn+ErlPFE9TONSZBm3DRI1CgNAAW1pgzQP4YvYPkEBxECoIROPeyG4Sir4afQ7Luz5pMu+fNc2uw4eMlmh5yv8MXGUlHzIEJDPwjuDIetcH5C4eJQP2Z+LlE6/ecoj12zy1RWzbj7hva6089TUEe8A+NG4RevutCiZGWq18zRJ9oMZzKcMAkS9jFMARcXRv7E+nuePgFDFaqvhj7dsxhwZYUtkKwb/5RPvPma3Qc1XOsG/Ry46yakrpaGW2+D/SR+vD4DAxZocHan+85AomX/jxPtO2pp2nps14sXVzwz/6xBsZkgr11rwH/HaYaLexzcARL0tARCA4PGqBNwoDlfrvvaLwVvRxPLJD44rCWY1R4PmJC7ZK7MMNd87t/QFC6j5GiKNBjW5pjOrJoffMuXh63zNFm2zufbLCfdP+J2LDeyvYMDwx0+7be3Fr27Grd7ChSI4RpNSMz4+SIiI6ooBoKiMj1q9LkLH6/4q3kHA7cFjgXsXD8rRVulqEzdMeXQvZ/7skshs56LDnDhUfKVH8/zdlYUMPnjELt7JQvhDif1Jm4fFy1acfOfSaXee/GJX2vhJx7XDreMWPveoJYPPDkhniOBwScrO0iqnBYjqiAGggAYN7jwIiBGgd3x8bn8NQA23meEabcdd0Xj7ACO71sQdp9zRXGsaNCUSOR8qX4wlHpRZhlpo7JOywVDzNagooig5KPO1MUlT0+k3T3nkWvjqikldXB/w3OxxrwL4/vjWV+4IotNhmKtJeT/znusDiOqEawAKaEsbhG8AesEn5vmthtXe4xvShrluH1u2NfP8N575wBGVpuarRXBZ4pKTVdyg2u/Yz9/bOqYFqhDRUhKXvwTgX4LGV98w5aFjtub8gFUtez2/+unL/irL/KyQVheahXaJS53rA4goT/ytIqqHznP7fRVvaIRWVHBVPNqe2Zombpr8yAggnavOnZe4ZJ+Pn7Yb8bq/q7x5BB8QqWtSxJNSXzv01qcfXeAm67Wn3XTEc11po3Pb4M93WfDUJduWt7sN3l8iwY7SUlKyLOOxwkQ5YQAoKN4FUCcOHz/xv4eA2zVgvmzGzzDefvvs3c+w8rT7d4ma3BTAzld1R0YaIw1pnx74P6lj22AGEY/IxbuZhT+t+cqpN0z52YIgtnTq9Se83pV23pp7UBuARSOWvHh/rPGMUK3O1Tg5EOJ42yBRDhgACmjQIPAmwLw5AAkQKghSxb0AfoSAO2SkbepqE39x3L3u0O3Kp8cl9w0JdnwSl5vTkCL9lHP7+wMzQ2q1jvMDovLBqU/HRsCkmyc9cpnhnRsm3zy5vSvtrJux32sAvjumdd1PQop5EJmrpfLOCJ5BgKgHuAaAqCc6F/hBgFDBi+bxZ5tTnCv72oqtGfxXTr1v/OHDSv8qwOJSVDrdadxc9dU+Nc/fXR3nB6RwGpUSVz7BRXIVZPvLbzvjoUMv3YqlqKtbRjy7+pk9/wSGlpBWbzTP9QFEPcHfnKJi9Ou5GB0Df4pXQsCNQXF1sp/9cshWNNF66k9HNJcGTy250rwkKo33lvX5ef7u8pYheI9Io3I5jmdnLjvi8EkPL7z+zHTp2bcev7orbXSeH3D/btc+/+w25abpIjIHFg7XuFQynwKh/wcmot7CAFBAbe2QpjJEBt4Y0zs+3s9fw7vwuC2kWOzex33RVuznXzzp0Z0GSXZWc9M2M8TsS5HGpWqD9vP3po/fBggyxC4ZCbNLVaPTbp380MJqml4/9faurQ9447yx7wP48Zglr98D9edY8DMlLh0AJ+D9AkRdwwBA1FUOHfv5q8hQxT1quBwR7tJ9bWNXm7j3uHvdlm2SUwY7uUTVnRhJvI3vxVP8+oqOHQ1VOHEu1uSoTPz+sbgzVk584Mp33mi68atPHtalAw5Wz9h9rbTi70eFDXdKWp2nUXyulpt3tLQGyzJwsQvRZ+OLYKLfRdCxn79jnn+tZPhfEjAX+9hy7Nn1wf/Gsx4atXm75LsS6TVJlExRcdts7TW9A403j9SnEMjgUhSfXorjq3bds/rjm6c+ckhXzw+wFoQXzh3++E47rPsfoVaZ42vttxrQJnEJorx2mOiz8A1AAQ0CEHgQUNdEABQINayH4PqsiquSMfbs1jRxw5RH94pCNk1FLohdsj8ApAN0nr87DPbJ9QHbROq+Ustqx9z4y4eucxOzxRNvOb5LxwrfP2GCB3DHiNa1T0ZSni6azRHgSE1KztKU5wcQ/QYGgOJiAPg8Dh3z/BVsEuD6kOHal1/EAyPPsFpXm7hx8kOD1cIUVZ0XBMcmrvOaXg5En+rX6wNE8P/Zu+84u6rrbvi/tfY+596ZkVCjm16N6b0JISwQAmlmJKEZddFL7MSxk7zvm+QJifOQN0+a49hxA0RVZdQ1Eh1UkAQYBAZMNyBME9Wozdx7ztlrPX/M4GAb2zOaezXlru8/yceBvbYDmrNm77XXilx8RIr076Fu1Ipx62e1tMrCxnvP+agj67zWePhHAH785aZ3HhLOGjkpTiMfHQl4aJbCrgWMaWNXAMZ8HgPIAyqQ0IK1wphOeVznj9CHOvPxb77okWHEuEMc/SRy0fmefduYXvv4/1GqbWOHHbOPfO4sCL6Tz/vbltSuveB6ur4Tzwa/9MrLEw78J0jr9Cwp3ipZsoPyVfZs0Jh2lgAYA/zPPT8DUsTLEvB3rYQJ/iBdhn21Qw1rAGDRmHUHN9ev/0fKubtyLjc+oqgmSFbR9/w7K2hAKimYXXXexWNi9nedXjvqX+eNevgrnVnn+cYjnngFj18NDVeG1pa1GkKRohhg+/FnKpulwhVoB4OqbRpgG0LbnwIFQoJNCixXxZ3RYbqxXyeWWTxu9ZeqkRsTO7rcsz+dmJGEBHbc3DVt9QEBIQTELh7E5P4fOLpwxdgNdxSzliWXrDj/jQ6t09goAO46ctkv10oqUzjFZBCdSFGO7dmgqVSWAFSg6u7eQE/h0fasr4BPIFjJhFlEWIuDtMNv8hY0rK7JJbmLcpSfIdDhOZ/vn0oCCd07prcvSiQBESHm3HGJpP+U8zUXr6xbPytpaW0e9+D5n3RkjZfrD3gPwHeOWfzGA6J+MiRrIJ87FFBoagmbqSyWAJjK096+VzOkugPrVfETFtzdmda919P1dNKY80/Pu/y1zFLvyQ8SCIqhw72AzE5QVRRDAY58lXN+REB6elRTPWZZ/fofFt07axsXN3aoyOLn4w9+lprw8yP4lyt8wDVKOo6rqvtrUmybL2BMBbBLsAqllXgB8Ln3/FrEc5Ti+sKnmOIO1bs68/FfXvfooafVjfo7z35ulc9d5tgPSiVFJvbh2FWCZkhDAmLul/O5CZ5oVj770j8tq3/oqI6uoY2Ql8cdsF6C/5qmyZ+GYnGtKooc5aw+wFQEOwGoVFJhCUDc9j80w+sAFgGYi0P0Z525DllW/8A+TPmxRDzVEZ/uOfKF0Aq1++Nu8dnY4YCAiOP9QNnfiMSjmusfmRUoLB67dPibHVnnxYY9dwC488j5m9Y4H01Q1SkEOomiHMTqA0wfZglApaqUX3A8PhvTuwWKxUy4Q1/Ao9SJJ30LGhZEueI+YxjVVyhoeM7H/YJkKEplte/tqRSKRIpgcoh9/sQ0Kx7p1I9eVr/21mIULW5ceGaH7mVennTQmwC+c/iCTQ+y+imMZLrLVe+jWdLeP8CYvqVSPgPmt1Bf//3/szG9AKQVj2qGq2kzvoaDdE1nPv5LRq/5TL+qwwAAIABJREFUcr6w938T0a3eR2M8c780VHb73p5KNCAJKZh9deTiEYCbmUvl9ubaDad0Zp1XGw565pXG/f7aZWFCaG1ZoiKtFOftWsD0OXYCYPoWRtu/1SkQCngRwFz2mMkH62Yc1vFlmmvX7U8O4+PIfz12VYdnmiJIZu17e7y2Z4OigohdVcTxxGIont5cv2Eme5k7etHQjj0bBBQTD9xw5C0vzaDdqqdA5EqCnMI+xyqZjR02fYIlABWotRWUj/vYIQABiNr+V0nwS2RYLIo50ZH6ZGeWufP8JYMH1Owx2rGbAZXhkc/5ShjT29f8T/+AVsQud1Am6f/WjEc1j310VsTp8lGLh23uyDovX/nl7QBuOmLupjXwmKRZ2sDMR5OPoSG1+gDTq1kCUIGqqtG3JgF87p6fBMtIcTvF2MCdeM9/zUk3+ov2Pvr8ITV7X6mE8yP2A4MGFCtsTG9f1D52mL2Ph6aheEKQaMzyuodv2/RMYeU33ry4Q9dBr0w56GUA/3jU4rfvFcmmI4SJvqrf7m31AR2+UTKmR7FLrQqlfWEaYHvfflGIFPCIpvgateJrdKiu6kwzn2X1Dx9Rt/9x/5yPo9tin5vAxANTSe2evw9pGztcBBP3i1xU613NzYecMPB7C+vXnNCZdV4cv9/jrdXFv4Do5aHYco+qttcH2Nhh0/vYCUCF6tUJQPtxvwYEZHhOA5q4gDn8Ff1lZ5ZZNHrDAbFHveOqyyP2JwIEO+7vuz7fVjhy8ZDYxddpSuetGLfudqR+4ZgVZ3Ro7PCbFx+eAFhx6D3vPRZvSyeS6jSonsJx3kua2Nhh02tYAlCheu3XPweAAS3gzaBocoq73KG6sTNLzB2zcmC/aODo2NNUAMNzLleVhKJN6qsgaUiQIUPOx0emWfJtRDKyeez6ORoKzXXNIz7oyBqvXbTPRwB++OWmt9awowYJWQN5fxRA0NSujkzPZ1cAFarXVQA6ADWABmyVIm4PRVzq3sffUyc//ovGrB7Rj/vfRELf9+wvcsxVhazVPv4VSNtbNxNzzpE/j8DfJZefuXjMmtrrr+94jvxS4/4/f/GjzTeoFi+XLP2xpulWru5n1wKmx7MTANOzMdqO+xNAW7CeAr5HimX+yx1/yw+0te8lCpdHLroq73N7BQkIas/6TFtbYVGCI9efOa6Ftp516jPrZ60cl904esm5L3VkDb32lAzA40cteP4pkX4P6o7tf05Mw8jHsGeDpqeyBKASMUgF3KMPARiAAzQDtIifB8E8X8CddIy+3ZllVl68ei+NXC0TX+04Oo2IkUhi7XvNb1AoMs2AEOBdPMQRf7OY4fzm+vW3Jllx0SUrv9qh+pIXG45OASw+ZN7r62KOplFIpoPpOI5yrFlq9QGmR7EEwPQ8MQAHSCt+SYomUsyNDtOnO7PE8trlVeSGXMS5/KUi4YK8z1elkkBsYI/5gxSZpBBi5HzumGJW+JdclLtoWf3a25Md769oeLBha0dWeX3yIR8A+M9j7nr7QVWZFpLCRJerOoBUIKk9GzQ9g9UAVKqe+Ou/B1ANaIpW2Y55pLicCvhb6uTHf3HtmlOIh/yIQDcycZ1nV1W0Ij/TCaKCYijCsY89+wuY+Mc1/Q64aXHd2vM6s87PJ+73rGDb/xLyU6VYmBWydAdX1Vh9gOkR7ASgUn2W+vWEk3AHwAOSIUErnqAUN3GKRThad3RmmUVj1h2c89yQd7lrcj5/aCJFa99ruiRoQFCC52i3HOcnIujZK8ZumLk9aZk76e7zX+3IGu3XAuvOaHrryU81WyWtO65WdqdylPMaMkCs34TpHpYAVKqe0AeA0dbBL4FQhmc1oIkD7qIj9PXOLLPg4tV75eJoVM7RZQQaFruYW7JO5Q7G/AFtY4cz2Y7Y5feDZN/uH9eMbK7fMAc5aa5tGvpWR1Z5rHH/AoDbDm16a21EOklD1gDIsRTnWFMbO2x2PUsAKlBrAVTVrxs3oGi75/eAFPAGFE1gzHeH4NnOVEl954ym/JF77TWqKo6nkdJXvYsGBQ1oDa3l27upaEkowJFD5OKz0lA8Xos8enndhlkKXVG//OztHVnjtcb9X6Prr//nI0685j4CTaIsnejy/fbTtAjNiuiZ93OmL7IaALNrMYD+gChSKWB2AC6ll/D3dJD+rDMf/xVj1h13xJ77fY84/rFnfwkzD0olQVAr8jPlFTQgaWsrXOPYX+yYf+CYb1w6YcOZHV1Db7hBXx6//5PbMv07yQozsqR1nkKLnO9nY4fNLmMnAJWoqq0V8C79PaN9TK+mSLUVj6pgpnsTi3m47sDBHV+muXbd/gFoZEdXV/nckUEFqVhVtdm12p4NBgABEcdDPPkpLVnLsOV1625Ecce8uvsufK0j67zTdi2w6thZzzye5QY+HFSuhMhp7GMbO2zKzhIAU16EtuP+DAhFPMuM2cmv0JQ/Qd/szId/7ph1A/sxjSamy5lwXt7nuRgSqFX2m26WSoIMKXKc2y9FcoPmay5srl17exr55eMXn/VhR9Z4bvrxLQBmHjz7pbW5uHqKZslEOP9lijza+gdYfYApPTtrqkBVAHRXXDR6ADkgtOJdyfDvzJhOB+u/50/QNzu6RBM18eKL15zf3+lPFPrfzvkRnhwXs4J9/E2PoVAkUgQRw7t4qDJ/LwrZLUtrV9ffeNKNHf5F641pX37l5edu/keSdAZC+kNJix9TXAWyZ4OmDCwBqFTlegVAaHvWVwWIoiCtWOgYjXwo/j86WJ/tzFKLxjxwWE39/v9WlYtnRS43MXJ+kEiwMb2mxxINCJLBs6+JXL429vmbv7Tfsf+9sG7dVzq6ht5wgz7feMgT27a/9peJ0NTQuv0BEMBRzvoHmJKyKwBTOg6fte8tSCs2QnEHC+bjcN3WmWUWj1+7t8+0tiqqucZzfIpCkYQEPaNpgTF/2K/HDmtAzPEecZy7DqEwfFn9YzcpFRaPXTq8Qydgb112XhHAfYc2vbqRMpoKCpcS8TEUxVFb/wA7ATNdYwmA6ToCkAdQBDTFRglYlBZwV/6Yzr3nXzlm5UDxQ0bmKDdVWEZ6jvOppBD7jd/0UokkYM2Qc7kvF7XwL4TcqJVjN8zaUQj3Nt57zkcdWeO1xsM/AvC9w2e9sSqq8pNClk5wLj68rai2aHmx2WmWAFSgQhEU50t0BRABiAFtxVtBMM8J5run8Ixr7PgF/fV0PR0/esSwvBt4BUFHebg9hYBiKJRki8Z0J1FBIWuFIxczuZGicnJNnh5eUrf6jiy3x/0NC45OO7LOq9MPfnb/2ze93L+/u0eSZAYiN87laoZI0mqnAWanWA1ABcrn0fYGcGdTgM/u+fOAKHZIC+aRYLJ/s71vfyc+/ksufvDw0+ou/D/VPj/Lu3iGI94z0aRtMpsxfUjQgExSENGQiOOGmHO3xMmn37lrzOqjO7rGW5cdVHzhkv0f2fzhL74pSXZlKLY+BHagKG/9A0yn2QlAhaKd/VnR3rdfMxSQ4qdZhttatmHJwBN0Cw7p+DKLx2/YwwUZ4+Kqazz5Mzx7FKVoY3pNn6bt0wYDMsQu3sup/BkTnbN07Nrb0YpFY+8b1qFx17/6+vAdAJYdtvjVJ32Sn8yRToXqcRTlWDNrK2w6xhIA03ExAAG0iKdBmAvGwvhQ3RR3YonltRur4FtHedVLCTwix7l+mWYo2HG/qSAKbZs2SA45F5+QZPqvyNNFy+rX3rmt347maXMu6lDh7C/GH/4OgP84YuHb9zmmqUiLkyhXfSBC2tY/wJg/wM6MKllHfkn47Li/BtAUH2qGf4ViBh2s/0EH6qbOhGuuXXOKouVHqrgxorjes++XSGLP+kzFChpQDEUwu5xz/kIC/2Dg9gE3LR277tzOrPPKhP2ea3m75e9BmC6Fllki0spxFUD2bND8fnYCUKFU/kgrYEJbeugASVBAK1ZQiu/9/RFYf0MnzxfnXfDAPv3yVVco+6vzLnegICCTACtfNqZN0ABogOdoUMR+EkJyXnP9hpmtms1sXD5sU0fWePMbhycAHvlS01tP1Ei4G2nxzwE5g6MYGoKNHTa/wxIA87scgAiQIoqa4XEQ7uACmujLuv2GTizTXLt6CHHuwn5V1dd458917JHYPb8xv1fQDBICIhftJSL/q0p1RHPt2pkc8itG333a+x1Zo32+wPzD5r/6U/a56UjTiUR0FEU5WH2A+TxLACpRFYDfNz+n/Z5fEvxMFfNZsZAO1Q4NNvnM3aPujlt9zYjY5aYx0YXe5YZkmtmzPmM64LPGV0yMnMudkWpyrHIY01y7dlZhm9zXsHr4jo6s84tJh78O4B+/Mu+Ne+CiaULpOBfn9tMQrD7AALAagIpUSMD0+X/2hLb3/P0AFbwrAf9BCS51h+i/0mGd+/gvu2jNCVQ98D+qfHxL5NwUYhpSlKLd8xvTSaLSVh/gXE3korHs4h9VD4y+t6z+kdM6s84Lkw/+qSt+/NdO5UpJk4VBtcj5mi9oK0yMbBfMCDE9hp0AVCBNkalDQlH7f8CAZNiOAu6lDDfyJ1iNUzr3EH/xqLV7uxxN8rn4KqboaLAilRRq9/zGdEkmGQgB3kV7MUVXUkjOa65fd2urtsxpXD5yU0fWaJ82eP9Bt296PK7WBiG+CqqnUhQzVEHOA1pUjq1QoJJYAlCB3iF8dAhjqaY4HBn6K/CEBsxxLViKY/XTzrznv6/h0UGFRC6KY38ZgPMiF/tUEohN6jOmZBSKtP1aIHbxIaLF/12lNRcsq193h89ld49uGt6h+oBNlx20BcDMI+58ZZ2vqZ6sWToRzh+qIQ0KPFEobP2gzP9VTA9CVpD1P1S1v6r+GzNf18G/PgXwV0T0/TJvrfRep92UcRYY/QFspAM617e/afx4jvSbI6LgLlXQhbGPdw9om4RmjCkvRw5MDmlItoBoVZrRHVn+rXsbFzZ2uNCGbnzSHz5k8BkOueEqKABY/lLjl14p47bLSlW/pKr3MPOxHfzrf0FElwFYX96d9VyWAHxORSUAXbCodsORMevXAbrEs98XpAgS7LjfmF3sc4nARyqyDBR9r275Gc91Zg0iIu0DHwJLADrPrgBMh9059sHBAzQ33jv6RsTxsQRGqinUBpEY0y2CBogKIhftTo6uLIZkeHPtIz9QJHPrmkd06Di/L3z8zc6xBMD8Ucvq1vdjlhEDkb+cQBfFLo4zySBqT4mM6W6KtoJbJkbO5w5Ns+S70PzFy+s23OpE7h29Yuin3b1H0zNZAmD+oOba1WeTy10OcG3ORXsGzZCE39dEwBjTXUQFSSiCmRFRdEEq6UnCuH953Zpbn/pUVn177XlW4W9+gyUA5gstHfvYgZHqFc7nZxDxQQCQhsTu+Y3p4UQFqaZw7IYQRZOVsuGnDdH5TfUP3dy4bMSL3b0/03NYAmB+w+1jVw8YLL4+Ynedc/5MJkIqqT3rM6YXaRs7nIGIEHO8j6p+q5ro3KW1a2a6/tpUO3f4x929R9P9rBOg+bW7R90dD5b4ryIXfy928ZnSPqnMPv7G9E6qbWOHM80Qc3xSzld9B63xv8yrXb5nd+/NdD9LAMyvbddB+xO7xryvGlgIBWvfa0wfISooSgGeXVVE8aRBbs+juntPpvtZAmB+Lapyv1Jk7wGAY7sdMqYvceTA7BA0ey/Lsl91935M97MEwPzauKWnfSJZ+g/b0q0PBMmKMcdgsn9FjOnNCIyII0gIWWu649EsLf7lmBVDn+3ufZnuZz/dzW8Yu2L4mozSy0WzvymGZCMUiDgG2ZAwY3oVAsGzh2OHJEtfUMU/UKZT61ec29zdezM9g53zmt8xfsnwdwB8d3nduvtEZLpoMjX2uf1FBUEyewpoTA/n2YPhUJTihxCdK4I7x64Y+lR378v0LHYCYH6vuuVDX6g94ey/DUGnF9PCsqChNXYxHP32HHFjTE/gyCF2OYhoMQ3FeyQL0wr+3b+wj7/5InYCYP6wG6BjMXTN0rFLf5ZlgycIhxnM7rScy+WtP4AxPUPbPb9HJmmSZunPRGVW3tNdY5YN+7C792Z6LksATIeMXTp2C4Bbltc9uhqql2SaTSLiE2P2SENq1wLGdIPP7vkJhBCyF1SlKZA21S8/xzr+mT/KrgBMp9QtP/O1Fn77PxzosizIv2chezfn8vD2bNCYXcqTR97nETT8qpglPwkiV77z9vP/f/0y+/ibjrGf2qbTGhc3CoBnAfy/y8asvk8h32Ty58cul8/sWsCYsmJiePIIEoqtSWFtSsX/GvQp7jtv7XkBOLu7t2d6EUsATJfUrxj+0J1jH3x6kNZMCFk2A4TTPUfeXgsYU1qfHfcHzaQoydNAOmuHhnmTl4/4oLv3ZnonSwBMl81Yev4nAG5aOeaJB4SSyakmM2IXHwkQMrH6AGO6huDJgYiRSfI6gDmqMq9+2XA76jddYjUApmRGrzj1jZ+uuPf/ZE4mJyG5OZX009jl4MjyTGN2hiOHKp9HJqG1GNJZKemMFn7n23bPb0rBfjKbkrpBb1AATwO4Ztn4Nc2FVL7JxGfnXC6XqtUHGNMRRAxPDmnI0tbQsjEV/OjDffPzrr3plKy792b6DksATNnULz63edkFDzwpVVWTU0knKXBCxFGUSYDCEgFjfhuB4dkj1QypZD/LkC2UkM26ZOVXf9ndezN9j10BmLKqf+CC9+qWD/3PVqErReRfQshe8ewRO5svYMznRRwh4giZhk1K4Tvik6ueOu6Bf7aPvykXOwEwu8SE5Wc8d+M1N76474dH3yeheGXE8fi8rx6QSBFB7FTTVC5HDjmXQzFrbRHVpQHZzUm8+/qGBUen9Rje3dszfZglAGaXufamazMA65smPLpRCsWVqWRfJ6IzY47zmWZWH2AqSttxv0MQyYoheTKR7GaCa6pffu727t6bqQyWAJhdrnHhmQUAi+ZfeN/jNXH/iRnSyUR8cswxUns2aPq4z97ziwoySX+uRPMz6Lxxy4e93t17M5XFEgDTbSbdd+HbAL6zvO6R+4l0kiBMi3zuANGAzK4FTB/kycOxRxKKH0JobuKz2U8vOXfjDZb1mm5gCUDX2Zeqi+qWn/McgOeWjl1/TxYK3/DgupzL51JJ7FrA9AlMDM8R0pAkScjuC0n47rPbh6399lqE8d29ub4jJSL7gdEJ9gqga1hV93zyySctkSqBsUvPXpd+ml2eZsmfFtLWx0Qk8RyByF4LmN6JwYg4gohImqZPJYq/UqTTx989bNW31yJ09/76kjRN9wZQ3d376E1I1U6ePqOq/VX135j5uo7+PSKyCcB8ImoiomcAe+BeCivHrDtYPU1SYDITH+s5QioJ7N9X0xsQCI49VAUi8nKQbCFRfm7d8tNe6O699TXbt2/fs6qqaiQRXUpE5xBRriN/n6r+goguA7C+vDvsuewEoIuY+SBm/mtVvTWE8DeFQuHQ7t5TXzB6xdA3Wvidf5U0uUpEv5+GtH3scNTdWzPmD/LskfdVEJGPg6QzA7Krn97y8D/Yx7/kcqpaW11d/UMi+j4zn9/Rj79pYycAn9N+AvDvzHztzvz9IiIAHlPVmcy8jIg+KfEWK9KqYavclt3cCHb+6555pOcob/UBpqdhajvuzyQUA7J1HPSHUaHlvpH3j2zp7r31MayqJwO4CsBYItpzZxaxEwArAvxtCiCoqhBRp09HmJkBnKWqJ6rqmBDCnd771QC2lHqjlaRtzjnub65dvVGYJ2Wi00hxUsRxnGkGtUTAdCMiQkQxUkkkC9nTqYY5SS6d27Bk+Pvdvbe+JkmSo733jUQ0lYi6etqq7T/rS7K33shOAH6TF5Hriehvibo+wk5VNwO4J4TQ5JxbTUSFEuyx4jXXbjiSmS8JJFMidkczHBIpdve2TAWKOAJAEJVXg2SLKOi8MSuGPtvd++prVPVwAPUAGlX15PZftrq65rMAphHRc13eYC9lCcDvmiAiNzPzwFItKCJvE1EzgNuI6IlSrVvJvj3s2+6YQeeenKf8dBBPqXK5wcVQQFArrDblx8TIuTxash07WHmeMt9eeOmtnza82JB29976ElUdDGCSqk4FcDIzl+yOX0SaiOg6IvpVqdbsbSwB+C2qunv7HX59qdcWkddU9WZmnkNEb5d6/UrUROC4fv2FTvUvCXyud5G3awFTLkQMB4aoICA8lmn2X1t/pUsvW3ueHUGVllfVr4rIt4hoBHNpq39FZCsRXUZES0q5bm9jCcAXUNVTVPUHzHx6OdYXkQ1ENLOlpeWempqazeWIUWnmnts8pGbgwBmsNB1MJ7ZPVbNEwJREW/veCGlIoSrPC8IcH7I7xqwc8W53762PiVT1VFWdRkQTiWhwqQOo6icA/v2FF174ztFHH13RJzaWAPx+x4vIN4loDBHtXurFRWQ7ET0M4E4A9xPRtlLHqESLxzx8nHPxZAImxi4+GABSqeg/46aLPEdgYhSz4rsEXQiXm1W7+NQnu3tffU2SJCd47ycR0XgiOrwcMVT1cQA3E9FsABV/amMJwB/w8ccf9x88ePAIAFeq6oWlPoYC2rJRVb2fiG4logcB6wneVauGrXJb+7uz2PPlRNyQ99X9bOyw6SwmRo5zaA2FVlUs0yAzi/l31zcubLRi3tLaP4QwjZmnEtHR5QggIq8R0R0AFhDRS+WI0RtZAtAB27ZtG1JdXT2RmS8FcCIRlTwREJHNRDQLwGwisiriEpg18pnq3eItY53z1zHR6cw+DjZ22PwRTAxHDkFFIPpk4DCz6LO5DQuG7+juvfUlqjo4TdOLvffXENHZO/P0ugMxNgNYnmXZzCiKrAD7t1gC0AmqeoSITCKiSwAcV4KXKL8jhPBzAPOZeQkRWeewElhQu27/HIXJzLmJSnJCzDGnklp9gPkNn93zZ5KBoM8LuSZkrXfVNg9/ubv31scMVNXh7ff8FxJRv1IHUNUPVfUhEZnnvb8Pdtz/hSwB6DzX0tJyYhzHDcw8npkPK3UAEUmJ6HEAC1pbWxdWV1dboVEXXU/X0yl1o05y4IkgNOZ8fGAmAZnVBxgoPMeIOUIhK76babrIZzpv9EnDHsMNdiVXQpGqDieiKSIykpn3LXUAEWkF8JCqznHOPQDg41LH6EssAdhJqhpnWXayc246EU0vUxa7A8DGNE1vi+N4AQA7guyi74+6Oz4gX3Oa1/hqZm6IOKoqStFOAyoUEyN2OYSQJqKhOWP5SX57ywZr31tyx4vItQDqmPlL5QjQXuB3Y2tr673V1dXvlSNGX2MJQNf5LMtqnXNXqepXmTlf6gCq2hJCaAbwE+/9OgBWzdZFs0beXz0gX9MQOX9d0OwMzxGCBqsPqBCf3fNnGkDgpyRLZm7Jts+eds9F9hqnhFR1PxGZBOAa51xZKvtDCK8y87xCoXBLVVXVL8sRo6+yBKBEtm/fvkdNTc04ANNV9fRyvBgIIbxLRAtDCHPbC1rsa9VFTXVrD6oiPxXQKUz8FccemaRQO/ntkz4/pjdI9rqAmtJicdaEe79q9TYlpKp7i8iY9mE7Z5aide9vCyG8TUTLiOhOIvppqdevBJYAlFihUDgkiqLxRDSNmY8vRwwReQVAEzPPBmAFSiWwYszaU4VpBhFPqoqqd297NmhthfsSRw6eIxSyli0KXiCit393y4OPrV37bfsHXTq5EEI9Ec0gouFEVFOGGJ+KyHIRufO9995bv//++9uzzJ1kCUCZqOpRqnpZ+x+EvcsRQ0SeVtVZzHyHjR7uuu+Pujs+uGrAuSL6Z47o4tjlXCqpXQv0ckyMiCKIBqQhWyWUfbeqtfiQ3fOXVpqm53jv/0xVLyjlLJXPE5H7ReSHzrkHicj++XWRJQDlRVmWnQfgKiIa4ZzbqbnVf4yqrgwh3Oace7iSB1uUysox6wZmTqd79tNVcKJ33lv/gN7n1/f8IQtE7uchS+Zkmc4af+8wa79dOqyqx6jqFADTylHgF0JIiOgZIpqHtj4pH5Y6RqWyBGDXqAkhXEREkwCMKEd2LCIfAbhPROZu27Zt3aBBg7aWOkalWTF+w9GSYZJnNx6kX2FySCXp7m2ZDog4BhGQZukbUFqcSZg7dsXQp7p7X31JkiRfiaKoDsBEIjqhHDFCCM8AWBxCWBjHsdVplJglALvQjh079s7n8yOZeTqAYUQUlzqGqr6lqveGEGZFUfRIqdevNAsaFkS54n6nMnQaGA1VUfXuxczGDvdUDEbO51AMxU9FdZk4mUVJ1Ya65pNbu3tvfYWq7gvgEgCTAZxERCUb0fsZEdkkIgtUtSmKoqcB2B+4MrAEoBuo6r4iMp6ZryWiY8oRQ0Q2AWhK0/SWXC73SjliVJJZI5+pHpDfep4j92fk3IWOHDKrD+gx2o77PRiENCSPBMj3tybRfdPuOd2e9ZWIquYB1IvItcx8BhFVlTqGiOxg5gWqehMRPQF78lxWlgB0oyRJjomi6DIA44jokHLEyLLsZ6p6q/d+MRG9U44YlWTxyA17+GqaQopLFXJ8zsWcWX1AtyEieIoQJAWBXshEZpPq7NrmoW919976kFyWZUPbZ6GMZ+aSV/aLyA5VXQdg5ocffnj33nvvbQV+u4AlAN1s1apVbvjw4acDmKaq9WVqj1kgonUiMpeZm4noo1LHqDTLL3rkWPU8hb1OjCh3sEKtrfAu5tnDkUchFN8mCQuh/s7a5jOf7u599RVNTU3c0NBwmqpOUdWxzrn9Sx1DVTMiWhdCmNva2rqsX79+H5Q6hvn9LAHoOaqyLDuHmS8HMLYcHQVFZDsRrQ4hzHz55ZfvPvroo+2L1QU3nvSk3++AllMz5asduUtiF+/W9mzQrivLiYnhKUYWCkUwLcmEZhbff2t942M2prdUisXi4VEUXQFgQjnmnQCAqj4vIjOZeTERWQe/bmAJQA/zwQcf1AwZMuRiIvpzIjqzTCMyP1HVpcwh+vJJAAAaaklEQVT8fQDPlHr9SrO8dmMVuHU0Ef8FM5/p4GDPBkvvs2d9ogEislE0fF/hFtcvP3t7d++tDxkQQphIRH/KzMeWI4CIvA9gTpqmN1p9UveyBKCHKhQKB0ZRNAXAZGY+ioh8qWOo6muqOouIFtjo4a5bNPrhA1wUz2DwJIIeFbmYM8ls0FAXfTamN2gGVXlVVRdlHO4Yt+Tcl7p7b32Fqg5OkuS8KIouI6ILylHZr6ofAHgohHC79/5BWCvzbmcJQA+nqicAmIC2QsGvlGF9AfCEiDQ555YAeKPUMSrNsvpHTmPiyaqYkPe5/YIGZGLFzDuj7Z7foRiK76liGUk6uzUa/mjjYvt4lMLmzZur99prr+EAJqnqKGbeo9QxRGSLqj4MYG77iN4tpY5hdo4lAL1DpKonoq1QcAIz71PqAKraqqobVXV2S0vLov79+1uhYBfcP/L+6m1V1WfmQFcQu9qI4/6pJFYf0EGfjelNQpKqysqUwkwOvMaO+0snTdOzvPeXARhDROX4mSIishbArYVC4f6ampr3Sx3DdI0lAL2IqsYhhKHMfC2Ai5i5f6ljiEirqj6sqj/y3j8AwAoFu2D2Rff07+f71ccu+hoIpzv2bP0Dfr/P3vMHDWDwxkQKNxcLrU2N911oLa5LRFUPUdXLVHWac+7gcsQIITwP4Dbn3GwA9uHvoSwB6J0GhhDqiGgqEZ1TjoYcIYQPiGh5kiRz8vn8owCKpY5RSZbXPXoouWwqI2qE6tGOvbUV/i0RRwABWRZeI5YFxTSdPX7F8Oe7e199yIEhhHoA051zp5QjgIi8BmBxlmVz4zj+WTlimNKxBKB32z+EUMvMU4norHIECCG8zsxLsiybG0WR9VLvguuvv57OeGrkqRLxNCga8z6/VyppxbcVZmJEHCPV4keS6bIg6ay06sMNDQsa7PSpBFR1kIiMJaIpAM5i5upSx2iv7F8cQpgXRdFjsJPDXsESgL7h4PanO9cy80HlCCAiL4vIfOfcTCJ6uxwxKkXThEfzuRRnE+QbjrnOs0cmlfdskInhOUImKYKEB4nwvcKn2aqG1cN3dPfe+opisVjrvb+OiIYxc79Sry8ioqpLVfXH3vv1AGzmQi9iCUAfoqrHhhD+nJnrmXn3MsX4KYAfENFyWDVvl8y+6J7+u0UDJjHpnypwXOQiBA19PhEgIjhyCCJQ6Csq6czA6S3jlp7/SXfvra9IkuQEZr6OmScx84BSry8iqapuBPAD59xSAJa09UKWAPQ9XlUvAHApgPOJaEipA6hqi6reIyKzvPerANjo4S5YVv/IUQBdyuAJjvlQZkYaMgB978+mZw8oI9X0TVVZ5gJuGbNi6LPdva++IkmSY7z3E9DWP+SIcsQQkadDCAu893Osg1/vZglAH6Wqg9M0vdA5N5WIvsrM5Zjc9QERrQwhzPHer4FN7tppCxoWRHHLXmewdzMIGBu73O6ZZn2mPoDJwXOEJCRbSbFCJcxqzb27unGhte8thdbW1gO89w3OuUZmPq0cMUTkFQALmHkBrINon2AJQB+3ffv2PWtqasYBuIKIyvWD4V0AC4joFiJ6rhwxKsWChtU1cau/wDn+E2Ye6TlCb54v0FbgFyENKTKVR1LN/ntgrt995y842U6NSmDLli0D+/XrN5aIrgJwCjOXvIOfiHwCYH4I4fYoijbCOvj1GZYAVIj24R7TAEwq49HgC0R0+9atWxcNGDDg9XLEqBSLR63d2+f9FEd8KaDHOPKcaYre8ueViBBxBJEAKL0SEGZlSGaNXTr8ze7eW1+gqtUhhHOdc1ep6uhyfPhVdQuAVSGEW51z9xGRvVvtYywBqDBpmp7unJtERPVEVPImICKSAHhUVee3jx5+p9QxKsmy+jUnRJSbrJAJkYsPEQjS0LNfWDnycMRINfslqSxPsnDnUycOe/KGG/pgUcOul8uy7ExmnkREtURU8vHhqrpDRNYBmNPS0nKPdQXtuywBqEDvvvtu1T777HOGqk5tTwRK/mJARHYAeERV5zDzMiLaVuoYleL2Yatyg/rHZ/rITVOicTH7wVkP7B/AxIg5RpIlRUCXpCG9szoprhl5/8iW7t5bX6CqJ4YQZjBzHTMfUo4YIvIoEd1ZLBbvyefzdlrTx1kCUMHaE4FzReTPmfkCInKljiEi21T1QRH5ThRFG9AXS9t3kZtqN1btpa0XsuNvOeZhjjwy7f62wp+174UKgoQng4bvVLcU7z7/wfPtnr80hqRpeq33/jIiOrwcAUIIbzHzTUR0B4C3yhHD9DyWABhs3bp1cE1NzRQiuhzA8cxc8kQghPAJEd2eZdntcRxboWAXNI14aN98/+gKCF3qnD+MySFIBu2G3MpzBIUglfRNKOaQ6s11y4dt2uUb6YNUdbCIXMTMf0JEZ5cpxvsA7s6y7MdRFD1Rjhim57IEwPyaqh4qIpMBNDrnji1HjBDCCwDmMvMCInqlHDEqxcL61SdH4MuZeGxEuS8pyS4bO+zIgYmRheR9hTZnEm4f1zx8/S4J3sepaj8iGiEi0wGMYuaaUscQkV8BuJeIZhPR/bAnvBXJEgDzO1T1RFWdgrYXA/uVYf0MwEYAc1taWppqamo2lzpGpWia8Gg+L9m5HNxVAEbHPq7KpHz9A1z7e/40KxYVdL+ozCzm0ocaFlj73hJwWZad65y7FMBFRLRHqQOISEpEq0TkFmZ+gIhsymIFswTAfKFVq1a5oUOHnuac+7qq1jrndit1DFVNRWSNqv7IOXcPEVlTmJ10/8hnqltyW8d7x99kcid+9mywVPUBTAxPHgpFKukLovKTLTuKc2Y8aO17S6FYLB4ex/HVqjqdmfcu9fqqClV9VlVvZOb5RGT/3IwlAOYP27x5c/Uee+xRB2AGMw8lov6ljiEinwJoZuY7VPVRIrKq8Z205OJHDo9ink6giUTuCCZC1sX6gIgjKAAJ2RsgLC5myW02prc0isXiYXEc1wGYTkQnlCOGiLwEYAkRzSKiF8sRw/ROlgCYDlHVfYlotIhMRNtI0ZK3FlbVTQCWA5hPRD8F0LPeufUSq4Z923064PwzIuenMlGtY7df0IDQyfoAxx6eHFJJP1DRlalk895Kt6/5xr0XW0OYLmptbd3Pe1/rnJsI4IwydfB7HUBzCGF+e4Gf/Xkyv8ESANMphULh4CiKxhDRFcxc8t9YRAQAXiGipWmazonj2AbF7KRb6pb1250GDSNyVxKotsrnoyQkf7Q+gImR4xyKIUnBdL9IuLmwvWVVgz3r67KPP/64/8CBA+uIaDoRnVWuEzUiWtQ+o+Mx2Ihe83tYAmB2SqFQOMR7f61zbjoR7VOOGCGEF5n5h0Q0H8DH5YhRCZbVre8HogbP7ltMOJbwxdcCBGqb1gdCkOwXovLD1uLW2Y33XmSd4LqOVfUMVf0GgDHlqOxX1YKqrheR//TePwCgZ7eMNN3OEgDTJWmankNEVzHzxcxcjo6CGRE9LCK3OOfuB/BpqWNUikVj1hwWk7+SGI2Oo0NAikwCAIVjD1ZCmiXvgGlxoOymsUvP/Xl377kvUNUTAUwGMLUcrXtFRFR1I4BZ7QV+H5Y6humbLAEwXaaq/UII5zPzNFUd6Zwrx7HmVgD3ENGdRGS/3eykbw9b5Y4f4M9m4DJirs+53GCAUAyF7QpZyUK3F/LvPdSwoMH+/9tFhULh0CiKphBRIzMfU44YIvKcqt7FzE1E9Go5Ypi+yxIAUzJbtmwZVFVVNcZ7fyUzn1uOGKr6vqquDCHcGEXRT8sRoxKsHr66Zks/uoC9m4KAvDDPUUruHbt0+Jbu3ltvp6q7i8hEIroCwHHM7EsdQ0TeE5G5zrk7icjqZMxOsQTAlJyq7ikiVxPRdGY+skwx3hGRm5xzswC8UY4YxnRSTZZlw4nom86588sU41MReUhEfuC9X12mGKZCWAJgyul4VZ2mqnXMfEQ5AojI40Q0C8BKItpUjhjG/BE1WZadxcyTAdQx85BSB1DVrar6CBHN+fDDD5fvueee1nnRdJklAKasVDXOsuwM59xktFU/l6O1cCuAdSIyn5lXENEHpY5hzBdJ0/QsIprUPqL3wFKvLyJFABvaX8LcTURvlzqGqVyWAJhd4oMPPqgZPHjwUOfc5apay8zVpY4hIlsArBGRW7z39wEoljqGMQCgqocDuBzAOABfJqKSxwgh/BzAbWmaLsrn82+WPICpeJYAmF1KVfuLyDhmvkpVT2fmuNQx2lsLLwgh3BxF0VOwDmimRNrrW8YT0bXlaITVHuOXAJalafqTOI5fKEcMYwBLAEw3aWlp+VIul2skoklEdFo5foMSkdeIqAltrYWtUtrsNFXdHcAFqjoNwIhytO5V1c2qujJJktn5fH4N0IUBDsZ0gCUAplslSfIV730DEU0losNLvX77v9/PiEgTM8+1QkHTGaoahxBGMvNlqjrCOTewDDFaROReVb3dObeaiLaVOoYxX8QSANMjJElyrPf+TwBMZObBpV4/hBCI6PEsy26OomghEW0vdQzTtyRJcrz3/k9U9RLnXMm7XAJACOFRZv4BgGb78JtdzRIA06NkWTaaiP6EiM5h5t1KvX77XPRFSZLclMvl1tnoYfPbVPUwEWlg5quJ6OAyrA8AL4nIPGa+1Sr7TXexBMD0ONu2bRtSXV1dy8wTVfWccgxOEZHNRLQEwPw333zz8YMOOsheDFQ4VT0AQK2ITHHOnVWOGCLyChEtJ6J5AJ4qRwxjOsoSANOTHaiqtao6hYjOLEehoKq+pqrLmXk27AdypRqSJEl9FEWTAZxFRCV/otrewnoJEc0josdhT1RND2AJgOnxisXiYd77SUR0GTMfWo4YIvKCqs5KkmR2VVWVHclWhkhVz1PV64joAiLqV+oAqrodwP0Abn7zzTdX2UmT6UksATC9hqqeAeBSAPVEtE8Z1g+qukFVb3XO3QPg/VLHMD1CpKonq+o0Imogoj1LHUBVC6r6hKresX379sUDBgz4ValjGNNVlgCYXmXz5s3Vu++++zBmngTgImYu+Q9vEdlORA+KyPxt27bdO3DgQJuQ10eo6gmqOhHAuHIMqlLVAOAJEbkrTdNl+XzeBlWZHssSANMrbdmyZWBNTc15zHwFEV1IRFGpY4jIhwBWEdEtRPQgACl1DLNrtLa27h/H8QwialTVo51zrtQx2htP3QFgARG9VOr1jSk1SwBMr6aqg0SkkZmvJaITyxFDRD4AMC9N05/kcjn7wd6LbN68uXrw4MHjoij6OhGdWY4Yqvqxqi7JsuxHcRw/XY4YxpSDJQCmT1DVQ1T1SgCXlONotz3G8wBuAbDEOgr2eDVZlp3tnLuiXMOnVHUrgNUhhFu9982wEyLTy1gCYPqUNE3PdM5NBDC2HONZVTUTkQ0A5jHzMiJ6r9QxzM578skn/fHHH3+Wc24yEdUR0b6ljhFCaCWiR4hozo4dO+7t16+fjZ82vZIlAKYvyqnqWSGES5l5LDMPKHUAVd0B4BEAdxBRM4AdpY5hOqe9de8MVR3nnCt5Bz8ACCE8KSK3eu+brYOf6e0sATB9WU2WZaOY+VoAQ5m5qtQBVHWbqi4nopuI6FEAaaljmD+stbX1gDiOLyGiq5n5qHLECCG8pqp3OeduJ6JXyxHDmF3NEgBTCfYKIUxofzp4KhGVfJSriGwCsCiEMD+Kop8ByEodw/wmVd0bwChVnQ5gGDP7UscQkV8CuDuEcGcURY+Wen1jupMlAKZiFIvFo7z3dcw8sRwvBtr/LD2nqouzLFsQx/HzpY5hgI8//rj/4MGDR6nqZGY+D0A5RvR+pKp3E9F8AOtsUp/piywBMJWGkiT5ivd+MhFdSkT7lTqAiKSq+pyIzPbezyEiKxIrkSzLRjDzVQBGMPMe5YihqitCCLc45x6yD7/pyywBMBVLVc9S1T8lojFE1L8cMUIIDwP4cXtrYSsU3ElJkhzNzJcz84wyfvh/lmXZrYVCYW7//v0/LkcMY3oSSwBMRVPVfAhhNDNfBuBcZi55IiAi2wAsJaI70XacXCh1jL5KVQ8BMB7AdCI6rhwxQggvMvMCALOI6BfliGFMT2QJgDFoKyhL03SM934aEZ1DRFyGGG+panMIYVYURY+Vev2+RFX3FJFLiGgqEZ1WplbPbwNYTERziOhJWCMfU2EsATDmc9p7xl8C4BrnXFmelKnqqwAWALiRiH5Zjhi9WJRl2Whm/pqqDnXOlfzpZvuwp6VZlt0YRdHjsKebpkJZAmDMF2ifGnc52joKHlCOGCKykZlvbGlpubu6uvqdcsToLd5666383nvvfZr3fjqA8UQ0uNQxVLVVVR9tH/e8FFaTYSqcJQDG/H5RlmXDnHOTAIwq04uBVgAPE9E8AA9U2ouBpqYmHjdu3KnOuUuI6BIiOqTUMVS1oKpPEFET2moxrIOfMbAEwJiOGJBl2TBmnkpEF5fjxYCqfgzg4RDCPO/9vQBaSx2jp1HVo0IIk4loHDMfRUTlGNH7jKrOa/+N/+VSr29Mb2YJgDEdtGXLlkG77bbbBar6NWY+txwxRORDACtDCD+KouiJcsTobh999FG/QYMGXQVgBhEdz8zlKLh8T1XvIKI7iejFUq9vTF9gCYAxnaSq+xLRdBGZwsxleZomIm8AmMXMc9F3fnPdLYQwkoiuJKIRZars/0RE7nXOzSSiVaVe35i+xBIAY3ZSkiTHxnE8RVXHE9ER5YghIhtVdXaSJIurqqp65YsBVY1DCMOdc9NV9WJmLnmBn4jsUNWH0JY03UtE20sdw5i+xhIAY7qGVfVUVZ0BYFI5Pm6qWhCRnwK4c/v27YsGDBjwaaljlIuqngrgclWtY+YvlSNGCGE9M88EsJKIPixHDGP6IksAjCmBTZs25fbbb7+hzPwtABcwc1zqGCJSBPCAiHzfe/8Qenbjmv1V9XJVvYKZDyxHABF5TVVvTJJkflVV1VvliGFMX2YJgDGlNSCE0OCcm6qqpxNRyRvZqOr7AO4CMJeInkIPamSjqvuKyMXMfCkRDS1HjBDCm0S0IoRwWxRFG8sRw5hKYAmAMWVQKBQOzeVyY1W1gYhOJqKSz6pX1ZdVdVEIYVEURU+Vev1OGhJCGMXMEwGcX47ER0TeFZF7ANzlnHvEZioY0zWWABhTRsVi8ag4ji9R1WnMfGSp11fVTFWfDyEsCCHMy+fzr5c6xh+Ry7JsJDNfRkTDiGj3UgdQ1RYiWlEsFmfHcbzKCvyMKQ1LAIwpP2pvLXwVgMnMPKjUAdoTgY2qeqNzbgmAshcKqurJqnodgHHMPKQcMURkg6r+xDnXjF3w38mYSmIJgDG7iKrGAEa0zxgYUaYXA9tV9T4RucM5t5qItpU6RpIkX3HOTSCiycz85VKvDwCq+jMRuStN0/n5fH5TOWIYU+ksATBmF9u2bdvu1dXVI4loGoCvMnOu1DFE5H20PYubQ0SrUZoXA/uHEBqJaBKAk8rRwU9EfgGgKcuypjiOnyn1+saY/2EJgDHdRFX3AFCnqtcy86nliBFCeJuIlqZp+qNcLrdTLXFVNU9EE0XkKiI6lYhKnrCEED4lonlEdGv7y4ae/MTRmD7BEgBjullra+sB+Xz+GhGZ7pwr1+jh14noxwDmENF7HfzbIlUdCuBbqnoBM+fLsK8CgDVE9F9E9CCArNQxjDFfzBIAY3oIVT1TVS9V1dHOuZKPHlZVIaK1qnpHS0vLPTU1Ne9/0V/3/PPPR0ccccTJ3vtJABqIaN8y7KUFwOMiMtc5txBW4GfMLmcJgDE9iKpWhxC+ysyT2kcPl+PFwBYReRjAXOfc/QC2fvZ/S5Lk+CiKGlX1kjI9W4SqPq2qc5h5CRHt6meLxph2lgAY0zMNUNVzReRrRHReOVoLq+pHqnpvCOHGKIreCiFcQkTTieg4IipHgd9rAOb0sQmHxvRalgAY04Op6p4AGgBcAeC4cnQUbB89/CERHV+OAj8R+QDAihDCTVEUPV7q9Y0xO8cSAPN/27t7FzmrKIDD57zzsduliyKIRQRBERSxsdsoYilBVMSAWJn/YfeP0NIykqAgiEiIVgsiYmkEG+t0wQ8IKDsf91o4YuEGo9nJOHuep5657yl/vNz3XrbA0dHRY9Pp9NWIuJCZT216nrvRWvtxtbHvg4g4zMxfNz0T8BcBANsj5/P506PR6LX440TBhzc90HFaay0zr7fWrgzD8EVm/rTpmYC/EwCwfcbz+fyZyWTyTu/99cw88c/z/qve+43W2nvDMHyWmbc2PQ9wZwIAttd4uVy+nJmXIuK5dXynf7dWV/R+mJnv29kP20EAwJbrvT/YWntldUTvs+v4YuBOWms3W2vXRqPR5cz8+n49F7h3AgBOid77o621C5n55jAMT675WT/33q/PZrPLu7u7X0bEb+t8HnDyBACcMrPZ7InxePzn1cMPnOTavfd57/2r1bHC1+zsh+0lAOB0ysVicX4Yhrd67y+ORqOz97JYa20eETdWF/ZciYhjjxEGtocAgNPtTO/9hYh4o/f+/DAMZ/7tAqud/R8vl8tPptPp92uYEdgAAQAF9N7PttZeGobhYkTsZebon/7TWruZmVcz86OI+DZc0QunigCAQlYhcDEzLw3DcO6437TWbmfm55n57uHh4Td7e3vL+z0nsH4CAArqvT/ee387Is5HxEOrNwK3I+K7+Xx+dTqdfhoRRxsdElgrAQBFHRwc5P7+/rmdnZ1HFovFbu/91mQy+SEiftn0bMD6CQAAKOjE7/wGAP7/BAAAFCQAAKAgAQAABQkAAChIAABAQQIAAAoSAABQkAAAgIIEAAAUJAAAoCABAAAFCQAAKEgAAEBBAgAAChIAAFCQAACAggQAABQkAACgIAEAAAUJAAAoSAAAQEECAAAKEgAAUJAAAICCBAAAFCQAAKAgAQAABQkAAChIAABAQQIAAAoSAABQkAAAgIIEAAAUJAAAoCABAAAFCQAAKEgAAEBBAgAAChIAAFCQAACAggQAABQkAACgIAEAAAX9Ds2u/WE7jiYeAAAAAElFTkSuQmCC"
    # endregion

    # Define delay options
    $delayOptions = @(
        "30 minutes",
        "1 Hour",
        "2 Hours",
        "4 Hours",
        "8 Hours",
        "24 Hours",
        "Let me choose when to update"
    )

    # region XAML Definition
    $xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        xmlns:d="http://schemas.microsoft.com/expression/blend/2008"
        xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
        Title="Update Required"
        Height="Auto"
        Width="500"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen"
        SizeToContent="Height">

    <Border CornerRadius="20" Background="White" BorderBrush="#FF255BE3" BorderThickness="4">
        <Grid Name="MainContentGrid">
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Header with Logo -->
            <Grid Grid.Row="0">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Image Name="Logo" Grid.Column="0" HorizontalAlignment="Left" Height="80" Margin="15,15,0,10" VerticalAlignment="Top" Width="80" />
                <TextBlock Grid.Column="1" HorizontalAlignment="Center" Margin="10,25,10,10" TextWrapping="Wrap" 
                           Text="Update Required" VerticalAlignment="Center" TextAlignment="Center" 
                           FontFamily="Arial" FontSize="22" FontWeight="Bold" Foreground="#FF255BE3"/>
            </Grid>

            <!-- Application Name -->
            <TextBlock Name="AppNameTextBlock" Grid.Row="1"
                       Margin="20,10,20,5"
                       HorizontalAlignment="Center"
                       FontSize="16" FontWeight="SemiBold" 
                       TextWrapping="Wrap" TextAlignment="Center"/>

            <!-- Update Message -->
            <TextBlock Grid.Row="2"
                       Margin="20,5,20,15"
                       HorizontalAlignment="Center"
                       FontSize="14" 
                       TextWrapping="Wrap" 
                       TextAlignment="Center"
                       Text="An update is available and needs to be installed. Please select when you would like to install the update:"/>

            <!-- Delay Selection Dropdown -->
            <StackPanel Grid.Row="3" Margin="20,10,20,15">
                <TextBlock Text="Delay update for:" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,8"/>
                <ComboBox Name="DelayComboBox" 
                          Height="35"
                          FontSize="14"
                          VerticalContentAlignment="Center">
                </ComboBox>
            </StackPanel>

            <!-- Action Buttons -->
            <StackPanel Grid.Row="4" Orientation="Horizontal" HorizontalAlignment="Center" Margin="20,10,20,20">
                <Button Name="UpdateNowButton" Content="Update Now" Width="120" Height="35" Margin="5" 
                        Background="#FF255BE3" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                <Button Name="DelayButton" Content="Delay Update" Width="120" Height="35" Margin="5" 
                        Background="#FF6C757D" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
            </StackPanel>
        </Grid>
    </Border>
</Window>
"@
    # endregion XAML Definition

    # Create a new XmlDocument object
    $xmlDoc = [System.Xml.XmlDocument]::new()
    [void]$xmlDoc.LoadXml($xaml)

    # Create an XmlNodeReader from the XmlDocument
    $xmlReader = [System.Xml.XmlNodeReader]::new($xmlDoc)

    # Parse the XAML
    $Window = [System.Windows.Markup.XamlReader]::Load($xmlReader)

    # Get references to named elements
    $DelayComboBox = $Window.FindName("DelayComboBox")
    $UpdateNowButton = $Window.FindName("UpdateNowButton")
    $DelayButton = $Window.FindName("DelayButton")
    $MainContentGrid = $Window.FindName("MainContentGrid")
    $LogoImage = $Window.FindName("Logo")
    $AppNameTextBlock = $Window.FindName("AppNameTextBlock")

    # --- Set the dynamic application name text ---
    $AppNameTextBlock.Text = $ApplicationNameForUI

    # --- Helper function to convert Base64 to BitmapImage ---
    function Convert-Base64ToBitmapImage {
        param([string]$Base64String)
        if ([string]::IsNullOrEmpty($Base64String)) {
            return $null
        }
        $bytes = [System.Convert]::FromBase64String($Base64String)
        $memoryStream = [System.IO.MemoryStream]::new($bytes)
        $bitmapImage = [System.Windows.Media.Imaging.BitmapImage]::new()
        [void]$bitmapImage.BeginInit()
        $bitmapImage.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bitmapImage.StreamSource = $memoryStream
        [void]$bitmapImage.EndInit()
        [void]$bitmapImage.Freeze()
        return $bitmapImage
    }

    # Set the Window Icon and Image control's Source from Base64
    if (-not [string]::IsNullOrEmpty($base64Logo)) {
        $Window.Icon = Convert-Base64ToBitmapImage -Base64String $base64Logo
        $LogoImage.Source = Convert-Base64ToBitmapImage -Base64String $base64Logo
    }

    # --- Populate the ComboBox with delay options ---
    foreach ($option in $delayOptions) {
        [void]$DelayComboBox.Items.Add($option)
    }

    # Set default selection to first option
    $DelayComboBox.SelectedIndex = 0

    # --- Event Handlers for Window Interaction (Dragging) ---
    [void]$MainContentGrid.Add_MouseDown({
        param($sender, $e)
        if ($e.LeftButton -eq [System.Windows.Input.MouseButtonState]::Pressed) {
            $Window.DragMove()
        }
    })

    # Update Now button handler
    [void]$UpdateNowButton.Add_Click({
        $Window.DialogResult = $true 
        $Window.Tag = @{
            Action = "UpdateNow"
            DelayOption = $null
            DelayMinutes = 0
        }
    
        Write-Host "User chose to update now."
    
        # --- Save Current Date/Time to Registry ---
        try {
            # Ensure the path exists. -Force creates parent keys if they don't exist.
            New-Item -Path $regAppKeyPath -Force -ErrorAction SilentlyContinue | Out-Null
        
            # Save the current date/time in the same format as delayed updates
            $currentDateTime = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            Set-ItemProperty -Path $regAppKeyPath -Name $regValueName -Value $currentDateTime -Force -ErrorAction SilentlyContinue
            Write-Host "Current date/time saved to registry: $currentDateTime"
        }
        catch {
            Write-Warning "Could not save current date/time to registry: $($_.Exception.Message)"
        }
    
        $Window.Close()
    })

    # Delay Update button handler
    [void]$DelayButton.Add_Click({
        $selectedOption = $DelayComboBox.SelectedItem
        
        if ($null -eq $selectedOption) {
            [System.Windows.MessageBox]::Show("Please select a delay time before clicking Delay Update.", "No Selection", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning)
            return
        }
        
        # Check if user wants to choose their own time
        if ($selectedOption -eq "Let me choose when to update") {
            # Show the date/time picker dialog
            $customDateTime = Show-DateTimePicker -ApplicationName $ApplicationNameForUI
            
            if ($null -eq $customDateTime) {
                # User cancelled the date/time picker
                Write-Host "User cancelled custom date/time selection."
                return
            }
            
            # Calculate minutes from now
            $timeSpan = $customDateTime - (Get-Date)
            $delayMinutes = [Math]::Ceiling($timeSpan.TotalMinutes)
            
            $Window.DialogResult = $true 
            $Window.Tag = @{
                Action = "Delay"
                DelayOption = "Custom: $($customDateTime.ToString('yyyy-MM-dd hh:mm tt'))"
                DelayMinutes = $delayMinutes
                DelayUntilDateTime = $customDateTime
            }
            
            # --- Save Selection to Registry ---
            try {
                New-Item -Path $regAppKeyPath -Force -ErrorAction SilentlyContinue | Out-Null
                $delayUntilTime = $customDateTime.ToString("yyyy-MM-dd HH:mm:ss")
                Set-ItemProperty -Path $regAppKeyPath -Name $regValueName -Value $delayUntilTime -Force -ErrorAction SilentlyContinue
                Write-Host "Update scheduled for custom time: $delayUntilTime"
            }
            catch {
                Write-Warning "Could not save selection to registry: $($_.Exception.Message)"
            }
            
            $Window.Close()
            return
        }
        
        # Calculate delay in minutes based on selection (for preset options)
        $delayMinutes = 0
        switch ($selectedOption) {
            "30 minutes" { $delayMinutes = 30 }
            "1 Hour" { $delayMinutes = 60 }
            "2 Hours" { $delayMinutes = 120 }
            "4 Hours" { $delayMinutes = 240 }
            "8 Hours" { $delayMinutes = 480 }
            "24 Hours" { $delayMinutes = 1440 }
        }
        
        $Window.DialogResult = $true 
        $Window.Tag = @{
            Action = "Delay"
            DelayOption = $selectedOption
            DelayMinutes = $delayMinutes
            DelayUntilDateTime = (Get-Date).AddMinutes($delayMinutes)
        }
        
        # --- Save Selection to Registry ---
        try {
            New-Item -Path $regAppKeyPath -Force -ErrorAction SilentlyContinue | Out-Null
            $delayUntilTime = (Get-Date).AddMinutes($delayMinutes).ToString("yyyy-MM-dd HH:mm:ss")
            Set-ItemProperty -Path $regAppKeyPath -Name $regValueName -Value $delayUntilTime -Force -ErrorAction SilentlyContinue
            Write-Host "Update delayed until: $delayUntilTime (Selected: $selectedOption)"
        }
        catch {
            Write-Warning "Could not save selection to registry: $($_.Exception.Message)"
        }

        $Window.Close()
    })

    # --- Show the Window and wait for user interaction ---
    $result = $Window.ShowDialog()

    # --- Process and return the results based on user's action ---
    $returnValue = $null 
    if ($result -eq $true) { 
        $returnValue = $Window.Tag
    } else { 
        Write-Host "Window closed without selection (treating as delay)."
        # Default behavior if window is closed - treat as "30 minutes" delay
        $returnValue = @{
            Action = "Delay"
            DelayOption = "30 minutes"
            DelayMinutes = 30
            DelayUntilDateTime = (Get-Date).AddMinutes(30)
        }
    }

    return $returnValue
}

# --- Example Usage / Command-Line Parameter Handling ---

Write-Host "Displaying update notification for: $AppName"
Write-Host "========================================`n"

$userChoice = Invoke-UpdateDelaySelector -ApplicationNameForUI $AppName

if ($userChoice) {
    Write-Host "`n========================================"
    Write-Host "User Response:"
    Write-Host "  Action: $($userChoice.Action)"
    
    if ($userChoice.Action -eq "UpdateNow") {
        Write-Host "  Update will begin immediately."
        # Add your update logic here
        # Example: Start-Process "path\to\updater.exe"
    } 
    elseif ($userChoice.Action -eq "Delay") {
        Write-Host "  Delay Option: $($userChoice.DelayOption)"
        Write-Host "  Delay Minutes: $($userChoice.DelayMinutes)"
        Write-Host "  Update scheduled for: $($userChoice.DelayUntilDateTime)"
        
        # Add your scheduled task or timer logic here
        # Example: Create a scheduled task to run the update at the specified time
    }
    Write-Host "========================================`n"
} else {
    Write-Host "`nNo valid response received."
}