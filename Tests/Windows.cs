using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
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

        void Exercise()
        {
            Require(Topmost && AllowsTransparency && Opacity==1 && hotId!=0,"检查置顶、背景透明与全局快捷键");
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
            Toggle(book.Rows.Last());
            Require(book.Rows.Last().Kind=="done","编辑后仍可勾选");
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
