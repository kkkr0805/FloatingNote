using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;

namespace FloatingNote
{
    internal static class Bridge
    {
        static readonly SecurityIdentifier user=WindowsIdentity.GetCurrent().User;
        static readonly string channel="FloatingNote-"+user.Value+"-"+Process.GetCurrentProcess().SessionId;
        static readonly Encoding utf8=new UTF8Encoding(false);
        internal static bool Valid(string action,string text) =>
            (action=="todo" || action=="note") && !string.IsNullOrWhiteSpace(text) && text.Length<=100000 &&
            (action!="todo" || text.IndexOfAny(new[]{'\r','\n'})<0);

        [STAThread]
        static int Main(string[] args)
        {
#if CHECK_WINDOW
            return NoteWindow.Test(args[0]);
#else
            if(args.Length==1 && args[0]=="mcp") return ServeMcp();
            if(args.Length>0)
                return args.Length==2 && Valid(args[0],args[1]) && Send(args[0],args[1])?0:1;
            using(var guard=new Mutex(true,@"Local\"+channel,out bool first)) {
                if(!first) return Send("show","")?0:1;
                var app=new Application {ShutdownMode=ShutdownMode.OnMainWindowClose};
                var file=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "FloatingNote","note.json");
                try {
                    var note=new NoteWindow(file);
                    note.Loaded+=(s,e)=>Task.Run(()=>Listen(note));
                    return app.Run(note);
                } catch(Exception ex) {
                    MessageBox.Show("便签未能打开，请保留原文件。\n"+file+"\n"+ex.Message,"浮动便签");
                    return 1;
                }
            }
#endif
        }

        static bool Send(string action,string text)
        {
            try {
                Mutex running=null;
                if(action!="show" && !Mutex.TryOpenExisting(@"Local\"+channel,out running))
                    Process.Start(new ProcessStartInfo(System.Windows.Forms.Application.ExecutablePath){UseShellExecute=false});
                else running?.Dispose();
                using(var pipe=new NamedPipeClientStream(".",channel,PipeDirection.InOut,PipeOptions.None,TokenImpersonationLevel.Identification)) {
                    pipe.Connect(4500);
                    var writer=new BinaryWriter(pipe,utf8,true);
                    writer.Write(action);
                    writer.Write(text);
                    writer.Flush();
                    return pipe.ReadByte()==1;
                }
            } catch(IOException) { return false; }
            catch(UnauthorizedAccessException) { return false; }
            catch(TimeoutException) { return false; }
        }

        static void Listen(NoteWindow note)
        {
            var rights=new PipeSecurity();
            rights.SetAccessRuleProtection(true,false);
            rights.AddAccessRule(new PipeAccessRule(user,PipeAccessRights.FullControl,AccessControlType.Allow));
            while(!note.Dispatcher.HasShutdownStarted) {
                using(var pipe=new NamedPipeServerStream(channel,PipeDirection.InOut,1,PipeTransmissionMode.Byte,PipeOptions.None,4096,4096,rights)) {
                    try {
                        pipe.WaitForConnection();
                        var reader=new BinaryReader(pipe,utf8,true);
                        string action=reader.ReadString(), text=reader.ReadString();
                        bool saved=note.Dispatcher.Invoke(()=>note.Receive(action,text));
                        pipe.WriteByte((byte)(saved?1:0));
                    } catch(IOException) { }
                    catch(FormatException) { }
                    catch(OperationCanceledException) { return; }
                }
            }
        }

        static object Tool(string name,string description) => new {
            name,description,inputSchema=new {type="object",properties=new {text=new {type="string",minLength=1,maxLength=100000}},
                required=new[]{"text"}, additionalProperties=false}
        };
        static object Error(object id,int code,string message) => new {jsonrpc="2.0",id,error=new {code,message}};
        static object Value(Dictionary<string,object> map,string key) =>
            map!=null && map.TryGetValue(key,out var value)?value:null;
        static object Rpc(string line)
        {
            Dictionary<string,object> request;
            try { request=Book.Json.Deserialize<Dictionary<string,object>>(line); }
            catch(Exception) {return Error(null,-32700,"无法解析请求");}
            if(request==null || !request.ContainsKey("id")) return null;
            var id=request["id"];
            if(id==null || Value(request,"jsonrpc") as string!="2.0") return Error(id,-32600,"无效请求");
            var args=Value(request,"params") as Dictionary<string,object>;
            object result;
            switch(Value(request,"method") as string) {
                case "initialize":
                    var version=typeof(Bridge).Assembly.GetName().Version.ToString(3);
                    result=new {protocolVersion="2025-06-18",capabilities=new {tools=new {}},
                        serverInfo=new {name="floating-note",version}};
                    break;
                case "ping": result=new {}; break;
                case "tools/list":
                    result=new { tools=new[]{Tool("add_note","追加 Markdown 笔记"),Tool("add_todo","追加一条单行待办")} };
                    break;
                case "tools/call":
                    string tool=Value(args,"name") as string;
                    string action=tool=="add_note"?"note":tool=="add_todo"?"todo":"";
                    var data=Value(args,"arguments") as Dictionary<string,object>;
                    var text=Value(data,"text") as string;
                    if(!Valid(action,text) || data.Count!=1) return Error(id,-32602,"请传入笔记或单行待办");
                    bool ok=Send(action,text);
                    result=new {isError=!ok,content=new[]{new{type="text",text=ok?"已写入浮动便签":"写入失败，请检查便签是否可以打开和保存"}}};
                    break;
                default: return Error(id,-32601,"未知方法");
            }
            return new {jsonrpc="2.0",id,result};
        }
        static int ServeMcp()
        {
            using(var input=new StreamReader(Console.OpenStandardInput(),utf8))
            using(var output=new StreamWriter(Console.OpenStandardOutput(),utf8){AutoFlush=true}) {
                string line;
                while((line=input.ReadLine())!=null) {
                    var reply=Rpc(line);
                    if(reply!=null) output.WriteLine(Book.Json.Serialize(reply));
                }
            }
            return 0;
        }
    }
}
