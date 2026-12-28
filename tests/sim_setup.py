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
types=dict(T_PLATE='via.gui.Panel',T_AIMUNIT='chainsaw.PlayerActionUpdaterInputUnit',T_WINDOW='chainsaw.ItemWindowGuiOpenParam',T_CONTROL='chainsaw.GuiControllerBehavior',T_GUIM='chainsaw.GuiManager',T_TABLE='System.Collections.Generic.Dictionary`2<chainsaw.GuiType,chainsaw.GuiControllerBehavior>',T_CTL1='chainsaw.VitalGuiControlBehavior',T_CTL2='chainsaw.FloatIconControlBehavior',T_CTL3='chainsaw.ItemNoticeGuiControlBehavior',T_POOL='System.Collections.Generic.List`1<chainsaw.GuiControllerBehavior.PoolObjectInfo>',T_POOLED='chainsaw.GuiControllerBehavior.PoolObjectInfo',T_FICON='chainsaw.FloatIconGuiBehavior',T_ICONP='chainsaw.FloatIconGuiBehavior.OpenParam',T_CASES='chainsaw.InventoryControllersInfo',T_OBSERVER='chainsaw.PlayerGuiObserver.Observer',T_VIBS='soundlib.SoundVibrationManager',T_SHAKE='soundlib.SoundVibrationManager.VibrationInfo',T_ROWS='System.Collections.Generic.List`1<soundlib.SoundVibrationManager.VibrationInfo>',T_WAVES='System.Collections.Generic.List`1<soundlib.SoundVibInfoByWav>',T_WAVE='soundlib.SoundVibInfoByWav',T_SHAKER='soundlib.SoundVibrationBehavior',T_ASKED='soundlib.SoundManager.RequestInfo',T_CALL='via.simplewwise.DurationCallbackInfo',T_FORCE='share.hid.Device.AdaptiveTriggerFeedbackParameter',T_GOVER='chainsaw.BehaviorTreeAction_MFSM_GoGameOver',T_STANCE='chainsaw.WeaponHoldStanceAdjusterUnit',T_TREE='via.behaviortree.BehaviorTree',T_ARG='via.behaviortree.ActionArg',T_CAMERA='via.Camera',T_SETUP='chainsaw.AttacheCaseSetupController',T_HPC='chainsaw.HitPoint',T_WORK='chainsaw.InteractTriggerKey.WorkKey',T_TRIGGER='chainsaw.InteractTriggerKey',T_STR='System.String',T_TR='via.Transform',T_GO='via.GameObject',T_COND='chainsaw.ChCommonPlContext',T_CM='chainsaw.CharacterManager',T_PM='chainsaw.PlayerManager',T_SCENE='via.Scene',T_RT='System.RuntimeType',T_SAVE='chainsaw.InventorySaveData',T_SLOT='chainsaw.InventoryItemSaveData',T_WEAPON='chainsaw.WeaponItem',T_ITEM='chainsaw.Item',T_KEPT='chainsaw.CsInventoryItem',T_BONEACT='chainsaw.IkHumanRetargetSwitchAction',T_BONES='chainsaw.IkHumanRetarget',T_SIGNUI='chainsaw.PlayerHeadActionSign.ActionSignGuiUnit',T_SIGN='chainsaw.PlayerHeadActionSign',T_PARRY='chainsaw.PlayerHeadActionSign.Parry',T_CASE='chainsaw.CsInventoryController',T_CONTENT='chainsaw.gui.inventory.CsInventory',T_NEXT='chainsaw.TempInventoryEquipInfo',T_ID='chainsaw.ContextID',T_FILTER='via.physics.FilterInfo',T_HELD='chainsaw.InventoryEquipInfo',T_GUI='via.gui.GUI',T_VIEW='via.gui.View',T_PANEL='via.gui.Panel',T_ICON='chainsaw.FloatIconGuiBehavior',T_RAY='via.physics.CastRayResult',T_GEAR='chainsaw.PlayerEquipment',T_GUN='chainsaw.Gun',T_HIT='chainsaw.HitController.DamageInfo',T_DEAD='chainsaw.PlayerBehaviorTreeAction_MFSM_PlayDeadMotion',T_ESCAPE='chainsaw.Ch1c0z0BehaviorTreeAction_CheckEscapeGrapple',T_BODY='chainsaw.EnemyBodyUpdater',T_SHOT='chainsaw.BehaviorTreeAction_MFSM_GenerateShell',T_THROW='chainsaw.ThrowingGrenadeGenerator',T_FOES="System.Collections.Generic.List`1<chainsaw.EnemyBaseContext>",T_FOE='chainsaw.EnemyBaseContext',T_DROP='chainsaw.DropItemContext',T_INFO='chainsaw.InventoryControllersInfo',T_CHOOSER='chainsaw.PlayerTargetSelector',T_P2='chainsaw.PlayerBaseContext',T_HEAD='chainsaw.PlayerHeadUpdater',T_ACT='chainsaw.BehaviorTreeScriptAction_RequestDirectionBase',T_PAD='via.hid.GamePadDevice',T_DEV='share.hid.Device',T_LOOK='chainsaw.PlayerLookAt',T_CMD='share.hid.Command',T_KEYS='share.hid.KeyAssign',T_COLOR='via.render.LDRColorCorrect',T_DEVS='System.Collections.Generic.List`1<share.hid.Device>',T_COORD='chainsaw.CharacterInstanceCoordinator',T_CATALOG='share.DictionaryCatalog`2<chainsaw.CharacterKindID,share.PrefabController>',T_KINDS='System.Collections.Generic.Dictionary`2<chainsaw.CharacterKindID,share.RefCounter`1<share.PrefabController>>',T_COSTUMES='chainsaw.CostumeManager',T_SET='share.DictionaryCatalog`2<System.UInt32,chainsaw.CostumeManager.Preset.Datas>',T_SETS='System.Collections.Generic.Dictionary`2<System.UInt32,share.RefCounter`1<chainsaw.CostumeManager.Preset.Datas>>',T_REF='share.RefCounter`1<chainsaw.CostumeManager.Preset.Datas>',T_FILES='share.PrefabController',T_SAW='chainsaw.Ch1d1z1HeadUpdater',T_SAVED='share.GameSaveCompletedEventArgs',T_LOADED='share.GameLoadCompletedEventArgs',T_LIST='System.Collections.Generic.List`1<chainsaw.CharacterContext>')
meths=dict(M_CHAR='System.Char::ToString(System.Char)',M_PAD='System.String::PadLeft(System.Int32)',M_SUB='System.String::Substring(System.Int32)',M_STR='System.String::ToString()',M_TNAME='System.RuntimeType::get_FullName()')
open(here+'/sim_types.h','w').write('enum { '+', '.join(f'{k} = {T[n]}' for k,n in types.items())+', '+', '.join(f'{k} = {M[n]}' for k,n in meths.items())+', T_ARR = %d };\n'%arr)
L=[f"{M['System.Activator::CreateInstance(System.Type)']}:n0",o('via.SceneManager::get_CurrentScene()','via.Scene'),o('via.SceneManager::get_MainView()','via.SceneView'),o('via.SceneView::get_PrimaryCamera()','via.Camera'),
 o('via.Component::get_GameObject()','via.GameObject'),o(GO+'create(System.String, via.Folder)','via.GameObject'),
 o(GO+'createComponent(System.Type)','via.gui.GUI'),o(GO+'getComponent(System.Type)','via.render.RenderOutput'),v(GO+'get_Valid()',1),
 o('via.gui.GUI::get_Asset()','via.gui.GUIResourceHolder'),v('via.gui.GUI::get_Ready()',1),o('via.gui.GUI::get_View()','via.gui.View'),
 f"{M['via.gui.TransformObject::addChild(via.gui.PlayObject)']}:h0",f"{M['via.gui.PlayObject::set_Priority(System.UInt16)']}:p0",
 f"{M['via.Scene::findComponents(System.Type)']}:a{t('via.gui.GUI')}"]
C='chainsaw.CharacterContext::';H='chainsaw.HitPoint::';K='chainsaw.CharacterManager::'
R=['chainsaw.CharacterManager::get_InstanceCoordinator()','chainsaw.CharacterInstanceCoordinator::get_HeadCatalog()','chainsaw.CharacterInstanceCoordinator::get_BodyCatalog()',H+'get_DefaultHitPoint()',H+'get_CurrentHitPoint()',H+'get_NoDamage()',H+'addDamage(System.Int32)',C+'get_HitPoint()',C+'get_BodyGameObject()',C+'get_Position()',C+'get_KindID()',
 K+'getPlayerContextRef()',K+'getPartnerContextRef()',K+'getControlTarget(chainsaw.CharacterControlIndex)',K+'get_ControlTargets()',K+'get_PlayerManager()',K+'get_PlayerContextList()',K+'get_PartnerContextList()',
 'AppSingleton`1<chainsaw.CharacterManager>::get_Instance()','System.Collections.Generic.List`1<chainsaw.CharacterContext>::get_Count()','System.Collections.Generic.List`1<chainsaw.CharacterContext>::get_Item(System.Int32)','System.Object::GetType()','chainsaw.PlayerLookAt::requestCameraLookAt()','via.GameObject::get_Name()','System.Array::get_Length()']
B=0x6a10250
print('FIXED='+','.join(L)); print('REAL='+','.join('%x'%(E[n]+B) for n in R))
# the co-op script needs more of the game: same names, on top of the previous list
c=lambda m,k,n=0:f'{M[m]}:{k}{n}'
P2=t('chainsaw.PlayerBaseContext'); HU=t('chainsaw.PlayerHeadUpdater'); PADL='via.hid.GamePad.WrappedArrayContainer_ConnectingDevices'; ID='chainsaw.ContextID::'
D='via.hid.NativeDeviceBase::'; DL='System.Collections.Generic.List`1<share.hid.Device>::'
X=[c(GO+'create(System.String, via.Folder)','d'),c(GO+'createComponent(System.Type)','c'),c(GO+'getComponent(System.Type)','c'),c(GO+'get_Components()','a',t('via.render.LDRPostProcess')),
 c(K+'getContextRef(chainsaw.ContextID)','q'),next(f'{M[m]}:r0' for m in M if m.startswith(K+'requestSpawn(') and m.count(',')==4 and 'UInt32)' in m),c(K+'requestSuspend(chainsaw.ContextID)','z'),
 c(K+'get_CostumeManager()','l',44),c(C+'get_HeadUpdater()','l',31),o(C+'get_BodyUpdater()','chainsaw.CharacterBodyUpdater'),v(C+'get_Valid()',1),c('chainsaw.CharacterHeadUpdater::get_Context()','s',P2),
 c('chainsaw.Context::get_ID()','s',t('chainsaw.ContextID')),o('via.GameObject::get_Transform()','via.Transform'),
 o('via.hid.GamePad::get_ConnectingDevices()',PADL),v(PADL+'::get_Count()',2),c(PADL+'::get_Item(System.Int32)','l',0),v(D+'get_DeviceKind()',1),v(D+'get_DeviceKindDetails()',8),c(D+'get_UniqueId()','l',1),
 c('share.hid.DeviceSystem::GetDeviceList(share.hid.User)','l',2),v(DL+'get_Count()',1),c(DL+'get_Item(System.Int32)','l',3),c('share.hid.Device::get_NativeDevice()','l',4),c('share.hid.DeviceSystem::linkDevice(share.hid.User, via.hid.NativeDeviceBase)','l',5),
 c('share.hid.KeyAssign::updateSub(share.hid.Device, share.hid.Command, System.Boolean)','l',7),c('share.hid.Device::get_AxisL()','w'),
 o('AppSingleton`1<chainsaw.GuiManager>::get_Instance()','chainsaw.GuiManager'),c('chainsaw.GuiManager::isOpenGui(chainsaw.GuiType, chainsaw.RenderOutputType)','l',8),
 c('chainsaw.PlayerHeadUpdater::get_InventoryController()','l',9),c('chainsaw.CsInventoryController::getSaveData()','l',10),c('chainsaw.WeaponItem::getCopy()','l',11),
 c('chainsaw.CsInventoryController::applySaveData(chainsaw.InventorySaveDataBase)','l',12),c('chainsaw.PlayerHeadUpdater::get_Equipment()','s',t('chainsaw.PlayerEquipment')),c('chainsaw.PlayerEquipment::requestEquipGun()','l',13),
 v(C+'get_DeviceUser()',1),o('via.render.LDRPostProcess::get_ColorCorrect()','via.render.LDRColorCorrect'),
 c('via.hid.GamePadDevice::get_AxisL()','w'),c('via.hid.GamePadDevice::get_AxisR()','w'),c('via.hid.GamePadDevice::get_Button()','l',6),
 o('AppSingleton`1<share.hid.DeviceSystem>::get_Instance()','share.hid.DeviceSystem'),o('chainsaw.OptionManager::get_Instance()','chainsaw.OptionManager'),o('AppSingleton`1<chainsaw.CameraSystem>::get_Instance()','chainsaw.CameraSystem'),
 o('chainsaw.CameraSystem::get_MainCameraController()','chainsaw.MainCameraController'),
 v('via.Component::get_Valid()',1),v('via.gui.GUI::get_RenderOutputID()',1),o('via.gui.PlayObject::get_Component()','via.gui.GUI'),c('via.gui.GUI::get_View()','l',14),c('via.Scene::findComponents(System.Type)','l',15),
 c('via.gui.TransformObject::get_Scale()','l',16),c('via.gui.TransformObject::set_Scale(via.vec3)','l',17),v('via.gui.TransformObject::get_ResolutionAdjust()',0),
 c('via.physics.System::castRay(via.physics.CastRayQuery)','l',18),c('via.physics.CastRayQuery::setRay(via.vec3, via.vec3)','l',19),v('via.physics.CastRayResult::get_NumContactPoints()',1),
 c('via.physics.CastRayResult::getContactPoint(System.UInt32)','l',20),c('chainsaw.gui.inventory.CsInventory::applyEquipInfo(chainsaw.EquipType)','l',21),
 c('via.Camera::get_AspectRatio()','l',22),c('via.Camera::get_FOV()','l',23),c('via.Camera::set_AspectRatio(System.Single)','l',24),c('via.Camera::set_FOV(System.Single)','l',25),
 c('chainsaw.AttacheCaseSetupController::get_LastPlayerCameraFOV()','l',26),c('via.render.RenderOutput::set_Region(via.Rect)','l',27),c('chainsaw.AttacheCaseSetupController::update()','l',28),
 c('chainsaw.InteractTriggerKey::getIconPos(via.GameObject, chainsaw.collision.GimmickSensorUserData)','l',29),o('chainsaw.InteractTrigger::get_Owner()','via.GameObject'),
 c('chainsaw.HitController.DamageInfo::get_AttackOwnerObject()','l',30),
 c(C+'setTransform(via.vec3, via.Quaternion)','l',32),c('chainsaw.EnemyBodyUpdater::get_Context()','l',33),
 v('chainsaw.WeaponItem::get_CurrentAmmoMax()',9),v('chainsaw.WeaponItem::get_CurrentAmmoCount()',7),c('chainsaw.CsInventoryController::getItemCountSum(chainsaw.ItemID)','l',43),o('chainsaw.CsInventoryController::getEquippedWeapon(chainsaw.EquipType)','chainsaw.WeaponItem'),
 c(K+'get_EnemyContextList()','l',34),c('System.Collections.Generic.List`1<chainsaw.EnemyBaseContext>::get_Count()','l',35),c('System.Collections.Generic.List`1<chainsaw.EnemyBaseContext>::get_Item(System.Int32)','l',36),
 c('chainsaw.PlayerTargetSelector::checkTargetType(chainsaw.EnemyBaseContext, System.Boolean, System.Boolean)','l',37),v('chainsaw.PlayerHeadUpdater::hasStealthKillWeapon()',1),
 c('chainsaw.ItemIDDefine::getItemType(chainsaw.ItemID)','l',38),c('chainsaw.DropItemContext::generateItemData()','l',39),c('chainsaw.DropItemContext::getCount()','l',40),
 c('chainsaw.DropItemContext::addCount(System.Int32, System.Boolean)','l',41),c('chainsaw.CsInventoryController::pickupItem(chainsaw.Item)','l',42),
 v('via.Prefab::get_Exist()',1),c('share.RefCounter`1<chainsaw.CostumeManager.Preset.Datas>::get_Item()','l',45),c('share.PrefabController::get_ResourcePath()','l',46),
 o('chainsaw.CsInventoryController::getItems()','System.Collections.Generic.List`1<chainsaw.Item>'),c('System.Collections.Generic.List`1<chainsaw.Item>::get_Count()','l',49),c('System.Collections.Generic.List`1<chainsaw.Item>::get_Item(System.Int32)','l',50),
 o('chainsaw.gui.inventory.CsInventory::getItemList()','System.Collections.Generic.List`1<chainsaw.CsInventoryItem>'),c('System.Collections.Generic.List`1<chainsaw.CsInventoryItem>::get_Count()','l',49),c('System.Collections.Generic.List`1<chainsaw.CsInventoryItem>::get_Item(System.Int32)','l',53),c('chainsaw.PlayerHeadUpdater::get_ActionSignDriver()','s',t('chainsaw.PlayerHeadActionSign')),v('chainsaw.PlayerHeadUpdater::hasParryWeapon()',1),c('chainsaw.Item::get_ItemId()','l',51),c('chainsaw.WeaponItem::.ctor(chainsaw.ItemID, System.Int32, chainsaw.ItemID, System.Int32)','l',52),c('chainsaw.Item::get_CurrentItemCount()','l',47),v('chainsaw.Item::get_StackMax()',20),c('chainsaw.Item::get_HasUseResult()','l',48),c('chainsaw.Item::get_UseResults()','a',t('chainsaw.ItemUseResult_HealHitPoint')),
 v('chainsaw.ItemUseResultInfoBase::getHealHitPoint()',300),v(C+'get_HitPointVital()',1),v('share.GameSaveCompletedEventArgs::get_SlotId()',3),v('share.GameLoadCompletedEventArgs::get_SlotId()',3),
 v('chainsaw.PlayerManager::updatePlayerAdaptiveFeedBackParam(chainsaw.PlayerBaseContext)',1),
 c('share.hid.Device::setAdaptiveTriggerFeedback(via.hid.AdaptiveTriggerMotor, System.Single, System.Single, System.Single, System.Single)','l',55),
 v('via.simplewwise.CallbackInfo::get_GameObjId()',77),v('via.simplewwise.DurationCallbackInfo::get_MediaId()',333),v('via.Transform::get_Parent()',0),
 v('chainsaw.OptionManager::getCurrentOptionValue(chainsaw.option.OptionID)',0)]
print('COOP='+','.join(L+X))

DI='System.Collections.Generic.Dictionary`2<chainsaw.GuiType,chainsaw.GuiControllerBehavior>::'
Y=[c('via.gui.TransformObject::get_Position()','w'),c('via.gui.TransformObject::get_GlobalPosition()','w'),c(DI+'get_Item(chainsaw.GuiType)','l',56),v(DI+'ContainsKey(chainsaw.GuiType)',1),c(GO+'get_Components()','a',t('chainsaw.FloatIconGuiBehavior')),o('via.GameObjectRef::get_Target()','via.GameObject'),
 v('chainsaw.gui.inventory.CsInventory::get_CurrRowSize()',7),v('chainsaw.gui.inventory.CsInventory::get_CurrColumnSize()',10),
 c('chainsaw.gui.GuiPlayObjectExtension::setItemIcon_uvs0100(via.gui.Texture, chainsaw.ItemID)','l',57),o('via.gui.Texture::get_UVSequence()','via.uvsequence.UVSequenceResourceHolder')]
# camera 1 with the fog that hangs in the air
print('FOG='+c(GO+'get_Components()','a',t('via.render.VolumetricFogControl')))
print('TWIN='+','.join(Y))
