# Usage: sim_setup.py listing.txt (from re4list). Writes sim_types.h and prints the FIXED and REAL variables.
import re,sys,os
T={};M={};E={};arr=0   # arrays (kind=2) have no name in v71: any of them will do
for l in open(sys.argv[1]):
    if l[0]=='T':
        a=l.split(' ',3); arr=arr or ('kind=2' in l and int(a[1])); T.setdefault(l[2:].split(' ',1)[1].split(' : ')[0],int(a[1]))
    elif l[0]=='M':
        m=re.match(r'M ([^(]+\([^#]*?\)) -> .*?#(\d+) enc=(-?\d+)',l)
        if m and m[1] not in M: M[m[1]]=int(m[2]); E[m[1]]=int(m[3])
t=lambda n:T[n]
o=lambda m,ty:f'{M[m]}:o{t(ty)}'
v=lambda m,n:f'{M[m]}:v{n}'
GO='via.GameObject::'
here=os.path.dirname(os.path.abspath(__file__))
types=dict(T_HPC='chainsaw.HitPoint',T_STR='System.String',T_TR='via.Transform',T_GO='via.GameObject',T_COND='chainsaw.ChCommonPlContext',T_CM='chainsaw.CharacterManager',T_PM='chainsaw.PlayerManager',T_SCENE='via.Scene',T_RT='System.RuntimeType',T_LIST='System.Collections.Generic.List`1<chainsaw.CharacterContext>')
meths=dict(M_CHAR='System.Char::ToString(System.Char)',M_PAD='System.String::PadLeft(System.Int32)',M_SUB='System.String::Substring(System.Int32)',M_STR='System.String::ToString()',M_TNAME='System.RuntimeType::get_FullName()')
open(here+'/sim_types.h','w').write('enum { '+', '.join(f'{k} = {T[n]}' for k,n in types.items())+', '+', '.join(f'{k} = {M[n]}' for k,n in meths.items())+', T_ARR = %d };\n'%arr)
L=[f"{M['System.Activator::CreateInstance(System.Type)']}:n{t('via.gui.Text')}",o('via.SceneManager::get_CurrentScene()','via.Scene'),o('via.SceneManager::get_MainView()','via.SceneView'),o('via.SceneView::get_PrimaryCamera()','via.Camera'),
 o('via.Component::get_GameObject()','via.GameObject'),o(GO+'create(System.String, via.Folder)','via.GameObject'),
 o(GO+'createComponent(System.Type)','via.gui.GUI'),o(GO+'getComponent(System.Type)','via.render.RenderOutput'),v(GO+'get_Valid()',1),
 o('via.gui.GUI::get_Asset()','via.gui.GUIResourceHolder'),v('via.gui.GUI::get_Ready()',1),o('via.gui.GUI::get_View()','via.gui.View'),
 f"{M['via.gui.TransformObject::addChild(via.gui.PlayObject)']}:h0",f"{M['via.gui.PlayObject::set_Priority(System.UInt16)']}:p0",
 f"{M['via.Scene::findComponents(System.Type)']}:a{t('via.gui.GUI')}"]
C='chainsaw.CharacterContext::';H='chainsaw.HitPoint::';K='chainsaw.CharacterManager::'
R=[H+'get_DefaultHitPoint()',H+'get_CurrentHitPoint()',H+'get_NoDamage()',H+'addDamage(System.Int32)',C+'get_HitPoint()',C+'get_BodyGameObject()',C+'get_Position()',C+'get_KindID()',
 K+'getPlayerContextRef()',K+'getPartnerContextRef()',K+'getControlTarget(chainsaw.CharacterControlIndex)',K+'get_ControlTargets()',K+'get_PlayerManager()',K+'get_PlayerContextList()',K+'get_PartnerContextList()',
 'AppSingleton`1<chainsaw.CharacterManager>::get_Instance()','System.Collections.Generic.List`1<chainsaw.CharacterContext>::get_Count()','System.Object::GetType()','via.GameObject::get_Name()','System.Array::get_Length()']
B=0x6a10250
print('FIXED='+','.join(L)); print('REAL='+','.join('%x'%(E[n]+B) for n in R))
