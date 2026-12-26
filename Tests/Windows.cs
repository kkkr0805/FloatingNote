using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Interop;
using System.Runtime.InteropServices;
using System.Windows.Threading;

namespace FloatingNote
{
    // 只编入测试程序。全部内容来自临时文件夹。
    internal sealed partial class NoteWindow
    {
        static void Require(bool condition,string message) {
            if(!condition) throw new Exception(message);
        }

        void Picture(string name)
        {
            UpdateLayout();
            var bitmap=new RenderTargetBitmap((int)ActualWidth,(int)ActualHeight,96,96,PixelFormats.Pbgra32);
            bitmap.Render((Visual)Content);
            var png=new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(bitmap));
            using(var fileStream=File.Create(name+".png")) png.Save(fileStream);
        }

        [DllImport("user32.dll")]
        static extern IntPtr SendMessage(IntPtr h,int message,IntPtr w,IntPtr l);

        void CheckBorder(int x,int y,int expected)
        {
            var point=PointToScreen(new Point(x,y));
            int coordinates=((int)point.Y<<16)|((int)point.X&0xffff);
            int hit=SendMessage(hwnd,0x84,IntPtr.Zero,new IntPtr(coordinates)).ToInt32();
            Require(hit==expected,$"缩放区域 {x},{y} 应为 {expected}，实际 {hit}");
        }

        void Exercise()
        {
            Require(Topmost && AllowsTransparency && Opacity==1 && hotId!=0,"检查置顶、背景透明与全局快捷键");
            Require(HwndSource.FromHwnd(hwnd).CompositionTarget.BackgroundColor.A==0,"窗口需要允许桌面底色透出");
            int w=(int)ActualWidth,h=(int)ActualHeight;
            CheckBorder(3,h/2,10); CheckBorder(w-3,h/2,11); CheckBorder(w/2,3,12); CheckBorder(w/2,h-3,15);
            CheckBorder(6,6,13); CheckBorder(w-6,6,14); CheckBorder(6,h-6,16); CheckBorder(w-6,h-6,17);
            Require(book.Rows.Count==1 && book.Rows[0].Text=="","新便签应为空");
            ReplaceRange("# 本周计划\n## 周五\n- [ ] 整理访谈记录\n- [ ] 确认下周安排\n### 灵感\n- 留一点时间阅读\n**随手记**",false);
            Require(book.Rows.Count==7 && book.Rows.Last().Markdown()=="**随手记**","检查 Markdown 粘贴与复制");
            SwitchTheme(false);
            Require(((SolidColorBrush)Resources[PaperKey]).Color.A<255,"白色底应半透明");
            editor.Selection.Select(Pointer(new Pos(3,0)),Pointer(new Pos(3,3)));
            Format("ink",5); Format("marker",2); Format("row",5);
            Require(book.Rows[3].Marks.Count==2 && book.Rows[3].Shade==5,"检查三个颜色层");
            Restore(undo,redo);
            Require(book.Rows[3].Shade==-1,"检查撤销");
            Restore(redo,undo);
            var para=(Paragraph)editor.Document.Blocks.ElementAt(2);
            var box=(CheckBox)((InlineUIContainer)para.Inlines.FirstInline).Child;
            box.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            Require(book.Rows[2].Kind=="done","复选框应切换完成状态");
            Picture("white");
            Act("theme");
            var color=((SolidColorBrush)Resources[PaperKey]).Color;
            Require(dark && color.R==54 && color.A<255,"蓝灰底应半透明");
            Picture("gray");
            Act("history");
            Require(history && Body.Content!=editor && book.Completed()[0].Context=="本周计划 › 周五","检查今天完成记录与标题");
            Picture("history");
            Act("history");
            Require(Body.Content==editor,"返回正文");
            Width=310;Height=310;
            Act("fold");UpdateLayout();
            Require(folded && Body.Visibility==Visibility.Collapsed,"折叠后隐藏正文");
            Act("fold");UpdateLayout();
            Require(!folded && Width==310 && Height==310,"折叠展开恢复大小");
            book.Day="2024-04-15";
            CheckDay();
            var read=Book.Load(file);
            Require(read.Past["2024-04-15"].Single().Text=="整理访谈记录" &&
                read.Rows.Single(x=>x.Task).Shade==5 && read.Rows.Count==6 && !read.Roll(Book.Today),"跨天归档、颜色保留、重复启动");
            var task=read.Rows.Single(x=>x.Task);
            Require(task.Marks.Count==2 && task.Marks.All(m=>m.Start==0 && m.End==3),"颜色应留在相同文字上");
            Require(Receive("todo","准备下周材料") && Book.Load(file).Rows.Last().Kind=="todo","助手写入待办");
            var last=book.Rows.Count-1;
            editor.Selection.Select(Pointer(new Pos(last,1)),Pointer(new Pos(last,2)));
            editor.Selection.Text="约";
            Require(book.Rows.Last().Text=="准约下周材料","直接键入");
            var edited=(Paragraph)editor.Document.Blocks.LastBlock;
            ((CheckBox)((InlineUIContainer)edited.Inlines.FirstInline).Child).RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            Require(book.Rows.Last().Kind=="done","编辑后仍可勾选");
            editor.Selection.Select(Pointer(new Pos(last,book.Rows[last].Text.Length)),Pointer(new Pos(last,book.Rows[last].Text.Length)));
            ReplaceRange("\n",true);
            Require(book.Rows.Last().Kind=="todo","回车继续下一项");
            ReplaceRange("\n",true);
            Require(book.Rows.Last().Kind=="body","空白待办退出列表");
            editor.Selection.Text="## ";
            FormatTyped(book.Rows.Last());
            Require(book.Rows.Last().Kind=="h2","手输 Markdown 标记");
            Format("body");
            editor.Selection.Text="- ";
            FormatTyped(book.Rows.Last());
            editor.Selection.Text="[ ] ";
            FormatTyped(book.Rows.Last());
            Require(book.Rows.Last().Kind=="todo","手输 Markdown 待办");
            ReplaceRange("- [ ] 粘贴",false);
            Require(book.Rows.Last().Text=="- [ ] 粘贴" && book.Rows.Last().Kind=="todo","待办内粘贴不吞前缀");
            var mid=new Pos(book.Rows.Count-1,2);
            editor.Selection.Select(Pointer(mid),Pointer(mid));
            ReplaceRange("# 示例",false);
            Require(book.Rows.Last().Text=="- # 示例[ ] 粘贴","行中粘贴保留标题符号");
            editor.SelectAll();
            ReplaceRange("合并\n- [ ] **下一行**",false);
            var edge=new Pos(0,2);
            editor.Selection.Select(Pointer(edge),Pointer(edge));
            Require(DeleteBoundary(System.Windows.Input.Key.Delete,edge) && book.Rows.Count==1 &&
                book.Rows[0].Markdown()=="合并**下一行**" && !editor.Document.Blocks.OfType<Paragraph>().First().Inlines.OfType<InlineUIContainer>().Any(),
                "跨行删除应保留文字标记并移除旧复选框");
            ShellAction(()=>{throw new UnauthorizedAccessException();},"无法创建");
            Require(notice=="无法创建","桌面只读时应提示并继续工作");
            var shortcut=Path.Combine(Path.GetDirectoryName(file),"test.lnk");
            CreateLink(shortcut);
            Require(File.Exists(shortcut),"应能在可写位置创建快捷方式");
            SetWindowPos(hwnd,IntPtr.Zero,-15000,-14000,0,0,0x15);
            EnsureVisible();
            Require(GetWindowRect(hwnd,out var bounds) && bounds.Left>-15000 && bounds.Top>-14000,"找回屏幕外的便签");
            bool handled=false;
            Messages(hwnd,0x312,new IntPtr(hotId),IntPtr.Zero,ref handled);
            Require(handled && !IsVisible,"隐藏窗口");
            Reveal(); Require(IsVisible,"重新打开");
        }

        internal static int Test(string path)
        {
            try {
                var app=new Application();
                var note=new NoteWindow(Path.Combine(path,"test.json"));
                note.ContentRendered+=(s,e)=>{
                    note.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle,new Action(()=>{
                        try {
                            note.Exercise();
                            note.Quit();
                        } catch(Exception error) {
                            File.WriteAllText("error.txt",error.ToString());
                            app.Shutdown(1);
                        }
                    }));
                };
                return app.Run(note);
            } catch(Exception error) {
                File.WriteAllText("error.txt",error.ToString());
                return 1;
            }
        }
    }
}
