using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace FloatingNote
{
    internal sealed partial class NoteWindow : Window
    {
        readonly ContentControl Body=new ContentControl();
        readonly Book book;
        readonly string file;
        bool dark, folded, history, quitting, recording, warned, saveFailed;
        string notice="";
        readonly DispatcherTimer tip=new DispatcherTimer {Interval=TimeSpan.FromSeconds(3)};
        readonly DispatcherTimer clock=new DispatcherTimer {Interval=TimeSpan.FromMilliseconds(800)};
        readonly DispatcherTimer resized=new DispatcherTimer {Interval=TimeSpan.FromMilliseconds(350)};
        Forms.NotifyIcon tray;
        IntPtr hwnd;
        int hotId;
        IVirtualDesktopManager desktops;

        internal NoteWindow(string path)
        {
            Title="浮动便签";
            file=path;
            book=Book.Load(file);
            book.Roll(Book.Today);
            dark=book.Dark??SystemDark();
            Topmost=true;
            MinWidth=290;
            MinHeight=220;
            var work=SystemParameters.WorkArea;
            Width=Math.Min(work.Width,Math.Max(MinWidth,book.Width));
            Height=Math.Min(work.Height,Math.Max(MinHeight,book.Height));
            Left=book.Left??work.Right-Width-24;
            Top=book.Top??work.Top+32;
            BuildChrome();
            InitEditor();
            UpdateBar();
            Render(new Pos(book.Rows.Count-1,book.Rows.Last().Text.Length));
            tip.Tick+=(s,e)=>{tip.Stop();notice="";UpdateBar();};
            resized.Tick+=(s,e)=>{resized.Stop(); Save();};
            SourceInitialized+=(s,e)=>{
                hwnd=new WindowInteropHelper(this).Handle;
                var source=HwndSource.FromHwnd(hwnd);
                source.CompositionTarget.BackgroundColor=Colors.Transparent;
                source.AddHook(Messages);
                if(!SetShortcut(book.Modifiers,book.KeyCode)) Tip("快捷键已占用，请在更多中修改");
                try { desktops=(IVirtualDesktopManager)Activator.CreateInstance(Type.GetTypeFromCLSID(
                    new Guid("AA509086-5CA9-4C25-8F95-589D3C07B48A"))); }
                catch(COMException) { desktops=null; }
            };
            Loaded+=(s,e)=>{
                SizeChanged+=(sender,args)=>Moved();
                LocationChanged+=(sender,args)=>Moved();
                EnsureVisible();
                MakeTray();
                Save();
                clock.Tick+=(sender,args)=>{CheckDay(); FollowDesktop();};
                clock.Start();
                editor.Focus();
            };
            PreviewKeyDown+=WindowKey;
            Deactivated+=(s,e)=>{if(recording) CancelShortcut();};
            Closing+=(s,e)=>{
                if(!quitting) {e.Cancel=true; Conceal();}
                else if(!Save()) {
                    quitting=false;
                    e.Cancel=true;
                    MessageBox.Show(this,"请先复制全文备份，再检查便签文件夹是否可写。","便签未保存");
                }
            };
            Closed+=(s,e)=>{
                if(hotId!=0) UnregisterHotKey(hwnd,hotId);
                clock.Stop(); tip.Stop(); resized.Stop();
                tray?.Dispose();
            };
        }

        // 使用屏幕坐标检查标题栏，避免把不同缩放比例下的窗口尺寸和物理像素混用。
        [StructLayout(LayoutKind.Sequential)]
        struct WindowBounds { public int Left, Top, Right, Bottom; }
        [DllImport("user32.dll")]
        static extern bool GetWindowRect(IntPtr window,out WindowBounds bounds);
        [DllImport("user32.dll")]
        static extern bool SetWindowPos(IntPtr window,IntPtr after,int x,int y,int width,int height,uint flags);

        void EnsureVisible()
        {
            if(!IsVisible || !GetWindowRect(hwnd,out var rect)) return;
            var header=System.Drawing.Rectangle.FromLTRB(rect.Left,rect.Top,rect.Right,rect.Top+36);
            foreach(var screen in Forms.Screen.AllScreens) {
                var visible=System.Drawing.Rectangle.Intersect(screen.WorkingArea,header);
                if(visible.Width>=96 && visible.Height>=20) return;
            }
            var work=Forms.Screen.PrimaryScreen.WorkingArea;
            int x=Math.Max(work.Left,work.Right-(rect.Right-rect.Left)-24);
            SetWindowPos(hwnd,IntPtr.Zero,x,work.Top+32,0,0,0x0001|0x0004|0x0010);
        }

        void Moved()
        {
            if(!IsLoaded || WindowState!=WindowState.Normal) return;
            book.Left=Left; book.Top=Top;
            if(!folded) {book.Width=Width;book.Height=Height;}
            resized.Stop(); resized.Start();
        }

        bool Save()
        {
            try {book.Save(file); saveFailed=false;}
            catch(IOException) {saveFailed=true;}
            catch(UnauthorizedAccessException) {saveFailed=true;}
            UpdateBar();
            return !saveFailed;
        }

        void UpdateBar()
        {
            RefreshChrome(dark,book.Rows.Count(r=>r.Kind=="done"),book.Rows.Count(r=>r.Task),folded,
                saveFailed?"未保存，请复制备份":recording?"请按组合键，Esc 取消":notice);
            if(history) chromeFooter.Visibility=Visibility.Collapsed;
        }

        void Tip(string text) { notice=text; UpdateBar(); tip.Stop();tip.Start(); }

        void CheckDay()
        {
            if(book.Day==Book.Today) return;
            var pos=Position(editor.CaretPosition);
            var current=book.Rows[pos.Line];
            book.Roll(Book.Today);
            undo.Clear(); redo.Clear();
            int index=book.Rows.IndexOf(current);
            Render(index<0 ? new Pos(0,0) : new Pos(index,pos.Offset));
            if(history) ShowHistory();
            Save();
        }

        internal bool Receive(string action,string text)
        {
            if(action=="show") {Reveal();return true;}
            if(!Bridge.Valid(action,text)) return false;
            CheckDay();
            var pos=Position(editor.Selection.Start);
            var end=Position(editor.Selection.End);
            var before=book.Rows;
            var rows=book.Rows=new List<Row>(before);
            if(rows.Count==1 && rows[0].Text=="" && rows[0].Kind=="body") rows.Clear();
            if(action=="todo") rows.Add(new Row {Kind="todo",Text=text.Trim()});
            else rows.AddRange(Book.Lines(text).Select(Row.Parse));
            if(!Save()) {
                book.Rows=before;
                UpdateBar();
                return false;
            }
            undo.Clear(); redo.Clear();
            Render(pos,end);
            if(history) ShowHistory();
            Tip(action=="todo"?"已添加待办":"已添加笔记");
            return true;
        }

        void Act(string action)
        {
            switch(action) {
                case "fold":
                    if(history) Back();
                    if(!folded) {
                        book.Width=Width; book.Height=Height;
                        folded=true;
                        MinWidth=242; MinHeight=46;
                        Width=242; Height=46;
                    } else {
                        Width=book.Width; Height=book.Height;
                        MinWidth=290; MinHeight=220;
                        folded=false;
                    }
                    UpdateBar();
                    if(!folded) editor.Focus();
                    break;
                case "theme": SwitchTheme(!dark);break;
                case "history": if(history) Back(); else ShowHistory();break;
                case "menu": Menu();break;
                case "copy":
                    try {
                        Clipboard.SetText(string.Join("\r\n",book.Rows.Select(x=>x.Markdown())));
                        Tip("已复制全文");
                    } catch(ExternalException) {Tip("剪贴板正忙，请重试");}
                    break;
                case "colors": if(!history) Palette();break;
                case "swatch": break;
                default: if(!history) Format(action);break;
            }
        }

        static bool SystemDark()
        {
            return Equals(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme",1),0);
        }
        void SwitchTheme(bool? value)
        {
            var start=Position(editor.Selection.Start);
            var end=Position(editor.Selection.End);
            book.Dark=value;
            dark=value??SystemDark();
            Save();
            Render(start,end);
            if(history) ShowHistory();
        }

        void Back() {
            history=false;
            Body.Content=editor;
            UpdateBar();
            editor.Focus();
        }
        void ShowHistory()
        {
            history=true;
            UpdateBar();
            var panel=new DockPanel{Margin=new Thickness(8,6,8,8)};
            var bar=new DockPanel{Margin=new Thickness(0,2,0,8)};
            var back=ToolButton("history",new TextBlock{Text="‹  返回"},"返回便签");
            back.Width=56;
            bar.Children.Add(back);
            var days=new Dictionary<string,List<Row>>(book.Past);
            var current=book.Completed();
            if(current.Count>0) {
                if(days.ContainsKey(book.Day)) current.InsertRange(0,days[book.Day]);
                days[book.Day]=current;
            }
            var dates=days.Keys.OrderByDescending(x=>x).ToList();
            var picker=new Button {Style=chromeButtonStyle,Width=114,Height=28,Visibility=Shown(dates.Count>0),
                Content=dates.FirstOrDefault()+"  ▾",ToolTip="跳到指定日期"};
            DockPanel.SetDock(picker,Dock.Right);
            bar.Children.Add(picker);
            bar.Children.Add(new TextBlock{Text="完成记录",Foreground=(Brush)Resources[TextKey],
                FontWeight=FontWeights.SemiBold, VerticalAlignment=VerticalAlignment.Center});
            DockPanel.SetDock(bar,Dock.Top);
            panel.Children.Add(bar);
            var log=new RichTextBox{IsReadOnly=true,BorderThickness=new Thickness(0), Background=Brushes.Transparent,
                VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
            log.Document.PagePadding=new Thickness(2,4,2,6);
            log.Document.Blocks.Clear();
            var sections=new Dictionary<string,Paragraph>();
            foreach(var date in dates) {
                var heading=ParagraphFor(new Row{Kind="h3",Text=date==book.Day?"今天":date});
                sections[date]=heading;
                log.Document.Blocks.Add(heading);
                string prev="";
                foreach(var r in days[date]) {
                    if(r.Context!=prev && r.Context!="") {
                        var path=ParagraphFor(new Row{Text=r.Context});
                        path.FontSize=12;
                        path.Foreground=(Brush)Resources[MutedKey];
                        log.Document.Blocks.Add(path);
                    }
                    prev=r.Context;
                    log.Document.Blocks.Add(ParagraphFor(r,true));
                }
            }
            if(dates.Count==0) log.Document.Blocks.Add(ParagraphFor(new Row{Text="勾选待办后，就能在这里回看。"}));
            picker.Click+=(s,e)=>{
                var list=new ContextMenu{PlacementTarget=picker,Placement=PlacementMode.Bottom};
                foreach(var date in dates) {
                    var item=new MenuItem {Header=date};
                    item.Click+=(sender,args)=>{ picker.Content=date+"  ▾";sections[date].BringIntoView(); };
                    list.Items.Add(item);
                }
                list.IsOpen=true;
            };
            panel.Children.Add(log);
            Body.Content=panel;
        }

        void Menu()
        {
            var menu=new ContextMenu{PlacementTarget=MenuAnchor,Placement=PlacementMode.Bottom};
            void Add(string label,Action callback,bool tick=false) {
                var item=new MenuItem{Header=label,IsChecked=tick};
                item.Click+=(s,e)=>callback();
                menu.Items.Add(item);
            }
            Add("跟随系统外观",()=>SwitchTheme(book.Dark.HasValue?(bool?)null:dark),!book.Dark.HasValue);
            Add("修改快捷键    "+(hotId==0?"未启用":Chord()),()=>{
                if(folded) Act("fold");
                Dispatcher.BeginInvoke(new Action(()=>{Activate();editor.Focus();recording=true; UpdateBar();}));
            });
            Add("创建桌面快捷方式",()=>ShellAction(Shortcut,"未能创建，请手动创建快捷方式"));
            Add("打开便签文件夹",()=>ShellAction(
                ()=>Process.Start("explorer.exe","\""+Path.GetDirectoryName(file)+"\""),"无法打开便签文件夹"));
            menu.Items.Add(new Separator());
            Add("隐藏便签",Conceal);
            Add("退出便签",Quit);
            menu.IsOpen=true;
        }

        void ShellAction(Action action,string message)
        {
            try { action(); }
            catch(Exception e) when(e is COMException || e is UnauthorizedAccessException || e is IOException ||
                e is System.ComponentModel.Win32Exception || e is System.Security.SecurityException) { Tip(message); }
        }

        void Shortcut()
        {
            string desktop=Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            if(!Directory.Exists(desktop)) {Tip("未找到桌面文件夹");return;}
            CreateLink(Path.Combine(desktop,"浮动便签.lnk"));
        }

        void CreateLink(string target)
        {
            if(File.Exists(target)) {Tip("桌面已有同名快捷方式");return;}
            dynamic shell=Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell",true));
            dynamic link=shell.CreateShortcut(target);
            link.TargetPath=Forms.Application.ExecutablePath;
            link.WorkingDirectory=Path.GetDirectoryName(Forms.Application.ExecutablePath);
            link.Save();
            Tip("已在桌面创建快捷方式");
        }

        void MakeTray()
        {
            tray=new Forms.NotifyIcon{Text=Title,Icon=System.Drawing.Icon.ExtractAssociatedIcon(Forms.Application.ExecutablePath)};
            var menu=new Forms.ContextMenuStrip();
            menu.Items.Add("显示便签",null,(s,e)=>Reveal());
            menu.Items.Add("退出便签",null,(s,e)=>Quit());
            tray.ContextMenuStrip=menu;
            tray.MouseClick+=(s,e)=>{if(e.Button==Forms.MouseButtons.Left) Reveal();};
            tray.Visible=true;
        }
        void Quit() {quitting=true;Close();}
        void Conceal()
        {
            Hide();
            if(!warned && tray!=null) {
                warned=true;
                tray.ShowBalloonTip(3500,Title,"点击右下角的便签图标"+(hotId==0?"":"或按 "+Chord())+"，就能重新打开。",Forms.ToolTipIcon.Info);
            }
        }
        void Reveal()
        {
            Show();
            EnsureVisible();
            FollowDesktop();
            Activate();
            if(!history && !folded) editor.Focus();
        }

        string Chord() => ((book.Modifiers&2)>0?"Ctrl+":"")+((book.Modifiers&1)>0?"Alt+":"")+
            ((book.Modifiers&4)>0?"Shift+":"")+KeyInterop.KeyFromVirtualKey(book.KeyCode);
        void CancelShortcut() {recording=false;UpdateBar();}
        void WindowKey(object sender,KeyEventArgs e)
        {
            var key=e.Key==Key.System?e.SystemKey:e.Key;
            if(key==Key.Escape) {
                e.Handled=true;
                if(recording) CancelShortcut();
                else if(history) Back();
                else Conceal();
                return;
            }
            if(!recording) return;
            e.Handled=true;
            if(key==Key.LeftCtrl || key==Key.RightCtrl || key==Key.LeftAlt || key==Key.RightAlt ||
                key==Key.LeftShift || key==Key.RightShift) return;
            int mods=(int)Keyboard.Modifiers;
            int code=KeyInterop.VirtualKeyFromKey(key);
            recording=false;
            if((mods&3)==0 || (mods&8)!=0 || code==0) Tip("请搭配 Ctrl 或 Alt");
            else if(!SetShortcut(mods,code)) Tip("快捷键已占用，请换一个");
            else {Save();Tip("已设置 "+Chord());}
        }
        bool SetShortcut(int mods,int code)
        {
            if(hotId!=0 && book.Modifiers==mods && book.KeyCode==code) return true;
            int next=hotId==1?2:1;
            if(!RegisterHotKey(hwnd,next,mods|0x4000,code)) return false;
            if(hotId!=0) UnregisterHotKey(hwnd,hotId);
            hotId=next;book.Modifiers=mods;book.KeyCode=code;
            return true;
        }
        IntPtr Messages(IntPtr h,int msg,IntPtr w,IntPtr l,ref bool handled)
        {
            if(msg==0x312 && w.ToInt32()==hotId) {
                handled=true;
                if(recording) CancelShortcut();
                else if(IsVisible) Conceal(); else Reveal();
            }
            if(msg==0x7E) Dispatcher.BeginInvoke(new Action(EnsureVisible)); // WM_DISPLAYCHANGE
            if(msg==0x1A && book.Dark==null && dark!=SystemDark()) SwitchTheme(null);
            return IntPtr.Zero;
        }
        void FollowDesktop()
        {
            if(desktops==null || !IsVisible || hwnd==IntPtr.Zero) return;
            if(desktops.IsWindowOnCurrentVirtualDesktop(hwnd,out var here)!=0 || here) return;
            var front=GetForegroundWindow();
            if(front!=IntPtr.Zero && desktops.IsWindowOnCurrentVirtualDesktop(front,out var on)==0 && on &&
                desktops.GetWindowDesktopId(front,out var id)==0 && id!=Guid.Empty)
                desktops.MoveWindowToDesktop(hwnd,ref id);
        }

        [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hwnd,int id,int mods,int key);
        [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hwnd,int id);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();

        [ComImport, Guid("A5CD92FF-29BE-454C-8D04-D82879FB3F1B"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IVirtualDesktopManager {
            [PreserveSig] int IsWindowOnCurrentVirtualDesktop(IntPtr hwnd,[MarshalAs(UnmanagedType.Bool)]out bool current);
            [PreserveSig] int GetWindowDesktopId(IntPtr hwnd,out Guid id);
            [PreserveSig] int MoveWindowToDesktop(IntPtr hwnd,ref Guid id);
        }
    }
}
