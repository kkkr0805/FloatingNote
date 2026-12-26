using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Shell;

namespace FloatingNote
{
    // 便签外观：顶栏、底栏、配色和缩放边。状态与动作在另一个 partial 里。
    internal sealed partial class NoteWindow : Window
    {
        // 配色资源名，深浅切换时只换画刷，控件自动跟着变。
        private const string PaperKey = "Chrome.Paper", EdgeKey = "Chrome.Edge", LineKey = "Chrome.Line",
            TextKey = "Chrome.Text", MutedKey = "Chrome.Muted", AccentKey = "Chrome.Accent",
            OnAccentKey = "Chrome.OnAccent", WashKey = "Chrome.Wash", HoverKey = "Chrome.Hover",
            PressKey = "Chrome.Press";

        private const double HeaderHeight = 46, FooterHeight = 44, Rim = 8;

        // 图标都画在 16×16 的格子里。
        private const string MoonIcon = "M13.2,9.6 A5.6,5.6 0 1 1 6.6,2.8 A4.8,4.8 0 0 0 13.2,9.6 Z";
        private const string SunIcon =
            "M5.4,8 A2.6,2.6 0 1 1 10.6,8 A2.6,2.6 0 1 1 5.4,8 Z M8,1.6 V3 M8,13 V14.4 M1.6,8 H3 M13,8 H14.4 " +
            "M3.5,3.5 L4.5,4.5 M11.5,11.5 L12.5,12.5 M3.5,12.5 L4.5,11.5 M11.5,4.5 L12.5,3.5";
        private const string HistoryIcon =
            "M2.6,8 A5.6,5.6 0 1 1 4.24,11.96 M0.9,6.4 L2.6,8.2 L4.4,6.5 M8.2,4.8 V8.2 L10.4,9.6";
        private const string CopyIcon =
            "M5.5,4.5 V3 A1,1 0 0 1 6.5,2 H10.5 L13.5,5 V10.5 A1,1 0 0 1 12.5,11.5 H10.5 " +
            "M3.5,4.5 H7.5 L10.5,7.5 V13 A1,1 0 0 1 9.5,14 H3.5 A1,1 0 0 1 2.5,13 V5.5 A1,1 0 0 1 3.5,4.5 Z";
        private const string MoreIcon =
            "M2.2,8 A1.2,1.2 0 1 1 4.6,8 A1.2,1.2 0 1 1 2.2,8 Z M6.8,8 A1.2,1.2 0 1 1 9.2,8 A1.2,1.2 0 1 1 6.8,8 Z " +
            "M11.4,8 A1.2,1.2 0 1 1 13.8,8 A1.2,1.2 0 1 1 11.4,8 Z";
        private const string UpIcon = "M3.5,10 L8,5.8 L12.5,10", DownIcon = "M3.5,6 L8,10.2 L12.5,6";
        private const string TodoIcon =
            "M4.2,2.5 H11.8 A1.7,1.7 0 0 1 13.5,4.2 V11.8 A1.7,1.7 0 0 1 11.8,13.5 H4.2 " +
            "A1.7,1.7 0 0 1 2.5,11.8 V4.2 A1.7,1.7 0 0 1 4.2,2.5 Z M5.4,8.3 L7.2,10.1 L10.7,6";
        private const string BulletIcon =
            "M5.8,4 H14 M5.8,8 H14 M5.8,12 H14 M2.2,4 H2.8 M2.2,8 H2.8 M2.2,12 H2.8";

        private WindowChrome chromeFrame;
        private Style chromeButtonStyle;
        private Border chromeEdge, chromeSeparator;
        private Grid chromeFooter, chromeGrips, chromeTitleArea, chromeRing, chromeRingDone;
        private StackPanel chromeInfo;
        private TextBlock chromeTitle, chromeCount, chromeStatus;
        private Path chromeRingArc, chromeThemeIcon, chromeFoldIcon;
        private Button chromeTheme, chromeHistory, chromeCopy, chromeFold;
        private bool chromeDark, chromeFolded, chromeHasProgress;

        internal FrameworkElement MenuAnchor { get; private set; }
        internal FrameworkElement ColorAnchor { get; private set; }

        // 在构造函数里调用一次，窗口显示之前。
        internal void BuildChrome()
        {
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.CanResize;
            UseLayoutRounding = true;
            SnapsToDevicePixels = true;
            FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI, Microsoft YaHei");
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            SetResourceReference(ForegroundProperty, TextKey);

            chromeFrame = new WindowChrome
            {
                CaptionHeight = 0,
                ResizeBorderThickness = new Thickness(Rim),
                GlassFrameThickness = new Thickness(0),
                CornerRadius = new CornerRadius(0),
                UseAeroCaptionButtons = false
            };
            WindowChrome.SetWindowChrome(this, chromeFrame);
            SourceInitialized += (s, e) => ApplyWindowFrame();

            chromeButtonStyle = MakeButtonStyle();
            PaintChrome(false);

            var layout = new Grid();
            layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(HeaderHeight) });
            layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            layout.Children.Add(BuildHeader());

            // 正文让开缩放边，滚动条不会和拖动区域重叠。
            Body.Focusable = false;
            Body.Margin = new Thickness(Rim, 0, Rim, 0);
            Body.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            Body.VerticalContentAlignment = VerticalAlignment.Stretch;
            Grid.SetRow(Body, 1);
            layout.Children.Add(Body);

            chromeFooter = BuildFooter();
            Grid.SetRow(chromeFooter, 2);
            layout.Children.Add(chromeFooter);

            chromeEdge = new Border { BorderThickness = new Thickness(1), IsHitTestVisible = false };
            chromeEdge.SetResourceReference(Border.BorderBrushProperty, EdgeKey);
            chromeGrips = BuildGrips();

            var root = new Grid();
            var paper = new Border { Child = layout, CornerRadius = new CornerRadius(16) };
            paper.SetResourceReference(Border.BackgroundProperty, PaperKey);
            root.Children.Add(paper);
            chromeEdge.CornerRadius = paper.CornerRadius;
            root.Children.Add(chromeEdge);
            root.Children.Add(chromeGrips);
            Content = root;
        }

        internal void RefreshChrome(bool dark, int done, int total, bool folded, string status)
        {
            chromeFolded = folded;
            PaintChrome(dark);
            ApplyWindowFrame();

            Visibility open = Shown(!folded);
            Body.Visibility = open;
            chromeFooter.Visibility = open;
            chromeSeparator.Visibility = open;
            chromeGrips.Visibility = open;
            chromeTheme.Visibility = open;
            chromeHistory.Visibility = open;
            chromeCopy.Visibility = open;
            if (chromeFrame.ResizeBorderThickness.Top != (folded ? 0 : Rim))
                chromeFrame.ResizeBorderThickness = new Thickness(folded ? 0 : Rim);

            chromeThemeIcon.Data = Geometry.Parse(dark ? SunIcon : MoonIcon);
            Describe(chromeTheme, dark ? "切换到浅色" : "切换到深色");
            chromeFoldIcon.Data = Geometry.Parse(folded ? DownIcon : UpIcon);
            Describe(chromeFold, folded ? "展开" : "收起");

            // 临时提示借用标题的位置，不碰正文。
            bool hasStatus = !string.IsNullOrWhiteSpace(status);
            chromeStatus.Text = hasStatus ? status : "";
            chromeStatus.ToolTip = hasStatus ? status : null;
            chromeStatus.Visibility = Shown(hasStatus);
            chromeInfo.Visibility = Shown(!hasStatus);

            chromeHasProgress = total > 0;
            if (chromeHasProgress)
            {
                done = Math.Max(0, Math.Min(done, total));
                chromeCount.Text = done + "/" + total;
                chromeInfo.ToolTip = "待办已完成 " + done + " 项，共 " + total + " 项";
                chromeRingDone.Visibility = Shown(done == total);
                chromeRingArc.Data = done > 0 && done < total ? RingArc((double)done / total) : null;
            }
            else
            {
                chromeInfo.ToolTip = null;
            }
            FitTitle();
        }

        // ---- 顶栏 ----

        private Grid BuildHeader()
        {
            var header = new Grid { Background = Brushes.Transparent };
            TextOptions.SetTextFormattingMode(header, TextFormattingMode.Display);
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            header.MouseLeftButtonDown += DragFromBlank;

            var mark = new Grid
            {
                Width = 17, Height = 17, Margin = new Thickness(18, 0, 8, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            var tile = new Rectangle { RadiusX = 5, RadiusY = 5 };
            tile.SetResourceReference(Shape.FillProperty, AccentKey);
            mark.Children.Add(tile);
            mark.Children.Add(CheckMark(17, 1.7));
            header.Children.Add(mark);

            chromeTitle = new TextBlock
            {
                Text = "便签", FontSize = 13, FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center
            };
            chromeTitle.SetResourceReference(TextBlock.ForegroundProperty, TextKey);

            chromeRing = BuildRing();

            chromeCount = new TextBlock
            {
                FontSize = 11, FontWeight = FontWeights.Medium, Margin = new Thickness(5, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            chromeCount.SetResourceReference(TextBlock.ForegroundProperty, MutedKey);

            chromeInfo = new StackPanel
            {
                Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left
            };
            chromeInfo.Children.Add(chromeTitle);
            chromeInfo.Children.Add(chromeRing);
            chromeInfo.Children.Add(chromeCount);

            chromeStatus = new TextBlock
            {
                FontSize = 12, FontWeight = FontWeights.Medium, TextWrapping = TextWrapping.Wrap,
                TextTrimming = TextTrimming.CharacterEllipsis, MaxHeight = HeaderHeight,
                VerticalAlignment = VerticalAlignment.Center, Visibility = Visibility.Collapsed
            };
            chromeStatus.SetResourceReference(TextBlock.ForegroundProperty, AccentKey);

            chromeTitleArea = new Grid { Margin = new Thickness(0, 0, 4, 0) };
            chromeTitleArea.Children.Add(chromeInfo);
            chromeTitleArea.Children.Add(chromeStatus);
            chromeTitleArea.SizeChanged += (s, e) => FitTitle();
            Grid.SetColumn(chromeTitleArea, 1);
            header.Children.Add(chromeTitleArea);

            chromeTheme = IconButton("theme", MoonIcon, "切换到深色", false);
            chromeThemeIcon = (Path)chromeTheme.Content;
            chromeHistory = IconButton("history", HistoryIcon, "完成记录", false);
            chromeCopy = IconButton("copy", CopyIcon, "复制全文", false);
            Button more = IconButton("menu", MoreIcon, "更多", true);
            MenuAnchor = more;
            chromeFold = IconButton("fold", UpIcon, "收起", false);
            chromeFoldIcon = (Path)chromeFold.Content;

            var buttons = new StackPanel
            {
                Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 9, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            foreach (Button button in new[] { chromeTheme, chromeHistory, chromeCopy, more, chromeFold })
                buttons.Children.Add(button);
            Grid.SetColumn(buttons, 2);
            header.Children.Add(buttons);

            chromeSeparator = new Border
            {
                Height = 1, VerticalAlignment = VerticalAlignment.Bottom, IsHitTestVisible = false
            };
            chromeSeparator.SetResourceReference(Border.BackgroundProperty, LineKey);
            Grid.SetColumnSpan(chromeSeparator, 3);
            header.Children.Add(chromeSeparator);
            return header;
        }

        private Grid BuildRing()
        {
            var ring = new Grid
            {
                Width = 13, Height = 13, Margin = new Thickness(9, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            var track = new Ellipse { StrokeThickness = 2 };
            track.SetResourceReference(Shape.StrokeProperty, PressKey);
            ring.Children.Add(track);

            chromeRingArc = new Path
            {
                StrokeThickness = 2, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round
            };
            chromeRingArc.SetResourceReference(Shape.StrokeProperty, AccentKey);
            ring.Children.Add(chromeRingArc);

            chromeRingDone = new Grid { Visibility = Visibility.Collapsed };
            var full = new Ellipse();
            full.SetResourceReference(Shape.FillProperty, AccentKey);
            chromeRingDone.Children.Add(full);
            chromeRingDone.Children.Add(CheckMark(13, 1.4));
            ring.Children.Add(chromeRingDone);
            return ring;
        }

        // 从 12 点方向顺时针画出已完成的比例。
        private static Geometry RingArc(double ratio)
        {
            double angle = ratio * 2 * Math.PI;
            var end = new Point(6.5 + 5.5 * Math.Sin(angle), 6.5 - 5.5 * Math.Cos(angle));
            var arc = new ArcSegment(end, new Size(5.5, 5.5), 0, ratio > 0.5, SweepDirection.Clockwise, true);
            var figure = new PathFigure(new Point(6.5, 1), new PathSegment[] { arc }, false);
            return new PathGeometry(new[] { figure });
        }

        // 位置不够时先收圆环留数字，再不够就只留圆环，不压到按钮。
        private void FitTitle()
        {
            double room = chromeTitleArea.ActualWidth;
            if (room > 0) chromeStatus.FontSize = room < 105 ? 11 : 12;

            chromeRing.Visibility = chromeCount.Visibility = Shown(chromeHasProgress);
            if (!chromeHasProgress || room <= 0) return;

            var free = new Size(double.PositiveInfinity, double.PositiveInfinity);
            chromeTitle.Measure(free);
            chromeRing.Measure(free);
            chromeCount.Measure(free);
            double text = chromeTitle.DesiredSize.Width + chromeCount.DesiredSize.Width;
            bool countFits = text <= room;
            bool bothFit = text + chromeRing.DesiredSize.Width <= room;
            chromeRing.Visibility = Shown(bothFit || !countFits);
            chromeCount.Visibility = Shown(countFits);
        }

        // 空白处拖动窗口；折叠时原地点一下就展开。
        private void DragFromBlank(object sender, MouseButtonEventArgs e)
        {
            if (e.ButtonState != MouseButtonState.Pressed) return;
            e.Handled = true;
            double left = Left, top = Top;
            DragMove(); // 松开鼠标才返回
            if (chromeFolded && Math.Abs(Left - left) + Math.Abs(Top - top) <= 3) Act("fold");
        }

        // ---- 底栏 ----

        private Grid BuildFooter()
        {
            var tools = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(2, 0, 2, 0) };
            tools.Children.Add(ToolButton("h1", HeadingLabel("1"), "一级标题  Ctrl+1（再点恢复正文）"));
            tools.Children.Add(ToolButton("h2", HeadingLabel("2"), "二级标题  Ctrl+2（再点恢复正文）"));
            tools.Children.Add(ToolButton("h3", HeadingLabel("3"), "三级标题  Ctrl+3（再点恢复正文）"));

            var divider = new Border { Width = 1, Height = 14, Margin = new Thickness(4, 0, 4, 0) };
            divider.SetResourceReference(Border.BackgroundProperty, EdgeKey);
            tools.Children.Add(divider);

            tools.Children.Add(IconButton("todo", TodoIcon, "待办  Ctrl+Shift+T", false));
            tools.Children.Add(IconButton("bullet", BulletIcon, "列表  Ctrl+Shift+L", false));
            tools.Children.Add(ToolButton("bold",
                new TextBlock { Text = "B", FontSize = 14, FontWeight = FontWeights.Bold }, "加粗  Ctrl+B"));

            var letter = new Grid { Width = 28, Height = 28 };
            letter.Children.Add(new TextBlock
            {
                Text = "A", FontSize = 14, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 5),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
            });
            var bar = new Rectangle
            {
                Width = 14, Height = 2.5, RadiusX = 1.25, RadiusY = 1.25, Margin = new Thickness(0, 0, 0, 4),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom
            };
            bar.SetResourceReference(Shape.FillProperty, AccentKey);
            letter.Children.Add(bar);
            Button colors = ToolButton("colors", letter, "文字颜色、文字底色和整行高亮");
            ColorAnchor = colors;
            tools.Children.Add(colors);

            var pill = new Border
            {
                Height = 34, CornerRadius = new CornerRadius(10), Margin = new Thickness(12, 0, 0, 8),
                HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Bottom,
                Child = tools
            };
            pill.SetResourceReference(Border.BackgroundProperty, WashKey);

            var footer = new Grid { Height = FooterHeight, Background = Brushes.Transparent };
            TextOptions.SetTextFormattingMode(footer, TextFormattingMode.Display);
            footer.MouseLeftButtonDown += DragFromBlank;
            footer.Children.Add(pill);
            return footer;
        }

        private static TextBlock HeadingLabel(string level)
        {
            var label = new TextBlock();
            label.Inlines.Add(new Run("H") { FontSize = 13, FontWeight = FontWeights.SemiBold });
            label.Inlines.Add(new Run(level) { FontSize = 9.5, FontWeight = FontWeights.Bold });
            return label;
        }

        // ---- 缩放 ----

        // 四边由 WindowChrome 负责；四角另外加大，右下角画出斜线提示。
        private static Grid BuildGrips()
        {
            var grips = new Grid();
            grips.Children.Add(Grip(10, HorizontalAlignment.Left, VerticalAlignment.Top, ResizeGripDirection.TopLeft));
            grips.Children.Add(Grip(10, HorizontalAlignment.Right, VerticalAlignment.Top, ResizeGripDirection.TopRight));
            grips.Children.Add(Grip(10, HorizontalAlignment.Left, VerticalAlignment.Bottom, ResizeGripDirection.BottomLeft));

            Border corner = Grip(23, HorizontalAlignment.Right, VerticalAlignment.Bottom, ResizeGripDirection.BottomRight);
            var lines = new Path
            {
                Data = Geometry.Parse("M12,16 L16,12 M8,16 L16,8 M4,16 L16,4"), StrokeThickness = 1.35,
                StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
                Opacity = 0.7, IsHitTestVisible = false
            };
            lines.SetResourceReference(Shape.StrokeProperty, MutedKey);
            corner.Child = lines;
            grips.Children.Add(corner);
            return grips;
        }

        private static Border Grip(double size, HorizontalAlignment x, VerticalAlignment y, ResizeGripDirection direction)
        {
            var grip = new Border
            {
                Width = size, Height = size, Background = Brushes.Transparent,
                HorizontalAlignment = x, VerticalAlignment = y
            };
            WindowChrome.SetResizeGripDirection(grip, direction);
            return grip;
        }

        // ---- 按钮 ----

        private Button IconButton(string action, string icon, string tip, bool filled)
        {
            var path = new Path { Data = Geometry.Parse(icon), Width = 16, Height = 16 };
            Button button = ToolButton(action, path, tip);
            var ink = new Binding("Foreground") { Source = button };
            if (filled)
            {
                path.SetBinding(Shape.FillProperty, ink);
            }
            else
            {
                path.StrokeThickness = 1.3;
                path.StrokeStartLineCap = path.StrokeEndLineCap = PenLineCap.Round;
                path.StrokeLineJoin = PenLineJoin.Round;
                path.SetBinding(Shape.StrokeProperty, ink);
            }
            return button;
        }

        private Button ToolButton(string action, UIElement content, string tip)
        {
            var button = new Button
            {
                Content = content, Style = chromeButtonStyle, Width = 28, Height = 28,
                Margin = new Thickness(1, 0, 1, 0),
                Focusable = false // 点工具不抢走正文的光标和选区
            };
            Describe(button, tip);
            button.Click += (s, e) => Act(action);
            return button;
        }

        private static void Describe(Button button, string tip)
        {
            button.ToolTip = tip;
            AutomationProperties.SetName(button, tip);
        }

        private static Style MakeButtonStyle()
        {
            var slot = new FrameworkElementFactory(typeof(ContentPresenter));
            slot.SetValue(ContentPresenter.ContentProperty, new TemplateBindingExtension(ContentControl.ContentProperty));
            slot.SetValue(HorizontalAlignmentProperty, HorizontalAlignment.Center);
            slot.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
            var face = new FrameworkElementFactory(typeof(Border));
            face.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            face.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(BackgroundProperty));
            face.AppendChild(slot);

            var style = new Style(typeof(Button));
            style.Setters.Add(new Setter(TemplateProperty, new ControlTemplate(typeof(Button)) { VisualTree = face }));
            style.Setters.Add(new Setter(BackgroundProperty, Brushes.Transparent));
            style.Setters.Add(new Setter(ForegroundProperty, new DynamicResourceExtension(MutedKey)));

            var hover = new Trigger { Property = IsMouseOverProperty, Value = true };
            hover.Setters.Add(new Setter(BackgroundProperty, new DynamicResourceExtension(HoverKey)));
            hover.Setters.Add(new Setter(ForegroundProperty, new DynamicResourceExtension(TextKey)));
            style.Triggers.Add(hover);
            var press = new Trigger { Property = System.Windows.Controls.Primitives.ButtonBase.IsPressedProperty, Value = true };
            press.Setters.Add(new Setter(BackgroundProperty, new DynamicResourceExtension(PressKey)));
            style.Triggers.Add(press);
            return style;
        }

        private static Path CheckMark(double size, double width)
        {
            var figure = new PathFigure(new Point(size * 0.27, size * 0.53), new PathSegment[]
            {
                new LineSegment(new Point(size * 0.44, size * 0.69), true),
                new LineSegment(new Point(size * 0.74, size * 0.34), true)
            }, false);
            var check = new Path
            {
                Data = new PathGeometry(new[] { figure }), StrokeThickness = width,
                StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round
            };
            check.SetResourceReference(Shape.StrokeProperty, OnAccentKey);
            return check;
        }

        private static Visibility Shown(bool visible)
        {
            return visible ? Visibility.Visible : Visibility.Collapsed;
        }

        // ---- 配色 ----

        private void PaintChrome(bool dark)
        {
            if (dark == chromeDark && Resources.Contains(PaperKey)) return;
            chromeDark = dark;
            SetTone(PaperKey, 0xEFFFFFFF, 0xEA36434D);
            SetTone(EdgeKey, 0x331D1D3A, 0x40FFFFFF);
            SetTone(LineKey, 0x141D1D3A, 0x14FFFFFF);
            SetTone(TextKey, 0xFF1D1D26, 0xFFF7F9FC);
            SetTone(MutedKey, 0xFF686878, 0xFFC6CFD9);
            SetTone(AccentKey, 0xFF5350D6, 0xFFBDBBFF);
            SetTone(OnAccentKey, 0xFFFFFFFF, 0xFF17171F);
            SetTone(WashKey, 0x0D35357A, 0x0FFFFFFF);
            SetTone(HoverKey, 0x1435357A, 0x1AFFFFFF);
            SetTone(PressKey, 0x2635357A, 0x2EFFFFFF);
        }

        private void SetTone(string key, uint light, uint dark)
        {
            uint c = chromeDark ? dark : light;
            var brush = new SolidColorBrush(
                Color.FromArgb((byte)(c >> 24), (byte)((c >> 16) & 0xFF), (byte)((c >> 8) & 0xFF), (byte)(c & 0xFF)));
            brush.Freeze();
            Resources[key] = brush;
        }

        // ---- 系统窗口边框 ----

        // Windows 11 用系统圆角和描边；Windows 10 不支持，保留自己画的直角描边。
        private void ApplyWindowFrame()
        {
            IntPtr handle = new WindowInteropHelper(this).Handle;
            if (handle == IntPtr.Zero) return;

            // 便签不需要最大化，去掉后拖到屏幕顶端也不会铺满。
            int style = ChromeNative.GetWindowLong(handle, ChromeNative.StyleIndex);
            if ((style & ChromeNative.MaximizeBox) != 0)
                ChromeNative.SetWindowLong(handle, ChromeNative.StyleIndex, style & ~ChromeNative.MaximizeBox);

            int round = 2;
            bool rounded = ChromeNative.DwmSetWindowAttribute(handle, ChromeNative.CornerPreference, ref round, 4) == 0;
            int edge = chromeDark ? 0x55483F : 0xDFDBDB; // 系统要的顺序是蓝绿红
            if (rounded) ChromeNative.DwmSetWindowAttribute(handle, ChromeNative.BorderColor, ref edge, 4);
            chromeEdge.Visibility = Visibility.Visible;
        }

        private static class ChromeNative
        {
            internal const int StyleIndex = -16, MaximizeBox = 0x00010000, CornerPreference = 33, BorderColor = 34;

            [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
            internal static extern int GetWindowLong(IntPtr window, int index);

            [DllImport("user32.dll", EntryPoint = "SetWindowLongW")]
            internal static extern int SetWindowLong(IntPtr window, int index, int value);

            [DllImport("dwmapi.dll")]
            internal static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
        }
    }
}
