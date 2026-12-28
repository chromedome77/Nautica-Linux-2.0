// Read-only unless the launcher provided a dedicated action socket. No text interface.
#define _GNU_SOURCE
#include "ControlChannel.h"
#include <poll.h>
#include <fcntl.h>
#include <errno.h>
#include <unistd.h>
#include <atk/atk.h>
#include <atk-bridge.h>
#include <glib-unix.h>
#include <json-glib/json-glib.h>
#include <sys/socket.h>
#include <sys/prctl.h>
#include <signal.h>

typedef struct {
    AtkObject parent;
    JsonNode *identity;
    int index,x,y,w,h;
    unsigned slot;
    gboolean enabled,checked,focused;
} Control;
typedef AtkObjectClass ControlClass;

static AtkObject *root;
static int channel=-1;
static uint64_t generation;
static gboolean outstanding;
static GPtrArray *items;
static void extents(AtkComponent *object,int *x,int *y,int *w,int *h,AtkCoordType type) {
    Control *c=(Control *)object;
    *x=c->x;*y=c->y;*w=c->w;*h=c->h;
}
static void component_init(AtkComponentIface *iface) {iface->get_extents=extents;}
G_DEFINE_TYPE_WITH_CODE(Control,control,ATK_TYPE_OBJECT,
                        G_IMPLEMENT_INTERFACE(ATK_TYPE_COMPONENT,component_init))

// ATK discovers interfaces by GType. Inspection-only controls must never advertise an action.
typedef Control ActionControl;
typedef ControlClass ActionControlClass;
static int actions(AtkAction *obj) {
    Control *c=(Control *)obj;
    return channel>=0 && c->parent.accessible_parent==root && c->enabled;
}
static const char *action_name(AtkAction *obj,int index) {
    return index==0 && actions(obj) ? "click":NULL;
}
static gboolean frame(int fd,GIOCondition condition,gpointer data);
static gboolean activate(AtkAction *obj,int index) {
    struct pollfd fd={.fd=channel,.events=POLLIN};
    if (index!=0 || outstanding || !actions(obj) || poll(&fd,1,0)!=0) return FALSE;
    ControlPress request={generation,((Control *)obj)->slot,control_time()+400};
    if (send(channel,&request,sizeof request,MSG_NOSIGNAL|MSG_DONTWAIT)!=sizeof request) return FALSE;
    // A successful press can publish a replacement tree before its reply. Consume it here
    // so the next AT-SPI call sees the resulting frame even when clients send keys rapidly.
    outstanding=TRUE;
    for (;;) {
        int64_t remaining=(int64_t)(request.deadline+100)-(int64_t)control_time();
        if (remaining<=0 || poll(&fd,1,(int)remaining)<=0 || fd.revents!=POLLIN) return FALSE;
        unsigned char answer;
        ssize_t size=recv(channel,&answer,1,MSG_PEEK|MSG_TRUNC|MSG_DONTWAIT);
        if (size<=0) return FALSE;
        if (size==1) {
            if (recv(channel,&answer,1,MSG_DONTWAIT)!=1) return FALSE;
            outstanding=FALSE;
            return answer==1;
        }
        frame(channel,G_IO_IN,NULL);
    }
}
static void action_init(AtkActionIface *iface) {
    iface->get_n_actions=actions;
    iface->get_name=action_name;
    iface->do_action=activate;
}
G_DEFINE_TYPE_WITH_CODE(ActionControl,action_control,control_get_type(),
                        G_IMPLEMENT_INTERFACE(ATK_TYPE_ACTION,action_init))
static void action_control_init(ActionControl *c) {}
static void action_control_class_init(ActionControlClass *cls) {}

static int count(AtkObject *obj) {return obj==root ? (int)items->len:0;}
static AtkObject *child(AtkObject *obj,int i) {
    return i>=0 && i<count(obj) ? g_object_ref(g_ptr_array_index(items,i)):NULL;
}
static int index_of(AtkObject *obj) {return ((Control *)obj)->index;}
static AtkStateSet *states(AtkObject *obj) {
    Control *c=(Control *)obj;
    AtkStateSet *s=atk_state_set_new();
    if (obj!=root && !obj->accessible_parent) {atk_state_set_add_state(s,ATK_STATE_DEFUNCT);return s;}
    atk_state_set_add_state(s,ATK_STATE_VISIBLE);
    atk_state_set_add_state(s,ATK_STATE_SHOWING);
    if (obj!=root && obj->role!=ATK_ROLE_LABEL) atk_state_set_add_state(s,ATK_STATE_FOCUSABLE);
    if (obj->role==ATK_ROLE_LIST_ITEM) atk_state_set_add_state(s,ATK_STATE_SELECTABLE);
    if (obj==root || c->enabled) {
        atk_state_set_add_state(s,ATK_STATE_ENABLED);
        atk_state_set_add_state(s,ATK_STATE_SENSITIVE);
    }
    if (c->checked) atk_state_set_add_state(s,obj->role==ATK_ROLE_LIST_ITEM ? ATK_STATE_SELECTED:ATK_STATE_CHECKED);
    if (c->focused) atk_state_set_add_state(s,ATK_STATE_FOCUSED);
    return s;
}
static void dispose(GObject *obj) {
    g_clear_pointer(&((Control *)obj)->identity,json_node_unref);
    G_OBJECT_CLASS(control_parent_class)->dispose(obj);
}
static void control_class_init(ControlClass *cls) {
    cls->get_n_children=count;cls->ref_child=child;
    cls->get_index_in_parent=index_of;cls->ref_state_set=states;
    G_OBJECT_CLASS(cls)->dispose=dispose;
}
static void control_init(Control *c) {c->index=-1;}
static AtkObject *get_root(void) {return root;}
static const char *toolkit(void) {return "PacificNativeKit";}
static const char *version(void) {return "1";}

static AtkRole role_of(const char *role) {
    if (!strcmp(role,"listItem")) return ATK_ROLE_LIST_ITEM;
    if (!strcmp(role,"label")) return ATK_ROLE_LABEL;
    if (!strcmp(role,"button")) return ATK_ROLE_PUSH_BUTTON;
    if (!strcmp(role,"textField")) return ATK_ROLE_ENTRY;
    if (!strcmp(role,"passwordField")) return ATK_ROLE_PASSWORD_TEXT;
    if (!strcmp(role,"toggle")) return ATK_ROLE_TOGGLE_BUTTON;
    if (!strcmp(role,"checkBox")) return ATK_ROLE_CHECK_BOX;
    return ATK_ROLE_INVALID;
}
static JsonObject *object(JsonNode *node) {
    return node && JSON_NODE_HOLDS_OBJECT(node) ? json_node_get_object(node):NULL;
}
static Control *parse(JsonObject *row,JsonNode *focus) {
    if (!row) return NULL;
    JsonNode *id=json_object_get_member(row,"id");
    JsonObject *bounds=object(json_object_get_member(row,"bounds"));
    const char *name=json_object_get_string_member_with_default(row,"label","");
    AtkRole role=role_of(json_object_get_string_member_with_default(row,"role",""));
    if (!object(id) || !bounds || !role || !*name || strlen(name)>512) return NULL;
    int x=json_object_get_int_member_with_default(bounds,"x",-1);
    int y=json_object_get_int_member_with_default(bounds,"y",-1);
    int w=json_object_get_int_member_with_default(bounds,"w",0);
    int h=json_object_get_int_member_with_default(bounds,"h",0);
    if (x<0 || y<0 || w<1 || h<1 || x>65535 || y>65535 || w>65535 || h>65535) return NULL;
    gboolean active=channel>=0 && (role==ATK_ROLE_PUSH_BUTTON || role==ATK_ROLE_LIST_ITEM) &&
        json_object_get_boolean_member_with_default(row,"pressable",FALSE);
    Control *c=g_object_new(active ? action_control_get_type():control_get_type(),NULL);
    c->x=x;c->y=y;c->w=w;c->h=h;
    c->identity=json_node_ref(id);
    c->enabled=json_object_get_boolean_member_with_default(row,"enabled",FALSE);
    c->checked=json_object_get_boolean_member_with_default(row,"checked",FALSE);
    c->focused=c->enabled && focus && json_node_equal(id,focus);
    atk_object_set_role(ATK_OBJECT(c),role);
    atk_object_set_name(ATK_OBJECT(c),role==ATK_ROLE_PASSWORD_TEXT ? "Password":name);
    return c;
}
static void clear_items(void) {
    while (items->len) {
        unsigned i=items->len-1;
        AtkObject *obj=g_ptr_array_steal_index(items,i);
        g_signal_emit_by_name(root,"children-changed::remove",i,obj,NULL);
        atk_object_set_parent(obj,NULL);
        atk_object_notify_state_change(obj,ATK_STATE_DEFUNCT,TRUE);
        g_object_unref(obj);
    }
}
static void refresh(GPtrArray *next) {
    gboolean same=items->len==next->len;
    for (unsigned i=0;same && i<items->len;i++) {
        Control *a=items->pdata[i],*b=next->pdata[i];
        same=G_OBJECT_TYPE(a)==G_OBJECT_TYPE(b) && json_node_equal(a->identity,b->identity) && a->parent.role==b->parent.role;
    }
    if (!same) clear_items();
    for (unsigned i=0;i<next->len;i++) {
        Control *b=next->pdata[i];
        if (!same) {
            b->index=i;
            atk_object_set_parent(ATK_OBJECT(b),root);
            g_ptr_array_add(items,g_object_ref(b));
            g_signal_emit_by_name(root,"children-changed::add",i,b,NULL);
            if (b->focused) atk_object_notify_state_change(ATK_OBJECT(b),ATK_STATE_FOCUSED,TRUE);
            continue;
        }
        Control *a=items->pdata[i];
        a->slot=b->slot;
        AtkObject *obj=ATK_OBJECT(a);
        if (strcmp(a->parent.name,b->parent.name)) atk_object_set_name(obj,b->parent.name);
        if (a->enabled!=b->enabled) {
            a->enabled=b->enabled;
            atk_object_notify_state_change(obj,ATK_STATE_ENABLED,a->enabled);
            atk_object_notify_state_change(obj,ATK_STATE_SENSITIVE,a->enabled);
        }
        if (a->checked!=b->checked) {
            a->checked=b->checked;
            atk_object_notify_state_change(obj,obj->role==ATK_ROLE_LIST_ITEM ? ATK_STATE_SELECTED:ATK_STATE_CHECKED,a->checked);
        }
        if (a->focused!=b->focused) {
            a->focused=b->focused;
            atk_object_notify_state_change(obj,ATK_STATE_FOCUSED,a->focused);
        }
        if (a->x!=b->x || a->y!=b->y || a->w!=b->w || a->h!=b->h) {
            AtkRectangle r={a->x=b->x,a->y=b->y,a->w=b->w,a->h=b->h};
            g_signal_emit_by_name(obj,"bounds-changed",&r);
        }
    }
}
static gboolean connect_renderer(int fd,GIOCondition condition,gpointer data);
#define WATCH (G_IO_IN|G_IO_HUP|G_IO_ERR)
static gboolean frame(int fd,GIOCondition condition,gpointer data) {
    char bytes[65536+sizeof generation];
    if (condition & (G_IO_HUP|G_IO_ERR)) {
        clear_items();
        if (channel>=0) {
            // The broker can replace a dead renderer while the accessibility service stays up.
            close(channel);
            channel=-1;
            outstanding=FALSE;
            generation=0;
            g_unix_fd_add(0,WATCH,connect_renderer,NULL);
        }
        return G_SOURCE_REMOVE;
    }
    ssize_t n=recv(fd,bytes,sizeof bytes,MSG_DONTWAIT|MSG_TRUNC);
    size_t prefix=channel>=0 ? sizeof generation:0;
    if (prefix && n==1) {outstanding=FALSE;return G_SOURCE_CONTINUE;} // late reply
    g_autoptr(JsonParser) parser=json_parser_new();
    if (n<=(ssize_t)prefix || n>=(ssize_t)(prefix+65536) ||
        !json_parser_load_from_data(parser,bytes+prefix,n-prefix,NULL)) goto empty;
    if (prefix) memcpy(&generation,bytes,sizeof generation);
    JsonObject *snapshot=object(json_parser_get_root(parser));
    if (!snapshot) goto empty;
    JsonNode *nodes=json_object_get_member(snapshot,"nodes"),*focus=json_object_get_member(snapshot,"focus");
    if (!nodes || !JSON_NODE_HOLDS_ARRAY(nodes)) goto empty;
    JsonArray *array=json_node_get_array(nodes);
    if (json_array_get_length(array)>128) goto empty;
    GPtrArray *next=g_ptr_array_new_with_free_func(g_object_unref);
    for (unsigned i=0;i<json_array_get_length(array);i++) {
        Control *c=parse(object(json_array_get_element(array,i)),focus);
        if (c) {c->slot=i;g_ptr_array_add(next,c);}
    }
    refresh(next);
    g_ptr_array_unref(next);
    return G_SOURCE_CONTINUE;
empty:
    clear_items();
    return G_SOURCE_CONTINUE;
}
// Listen only between renderers. Never carry a control or pending reply across connections.
static gboolean connect_renderer(int fd,GIOCondition condition,gpointer data) {
    if (condition & (G_IO_HUP|G_IO_ERR)) return G_SOURCE_REMOVE;
    channel=accept4(fd,NULL,NULL,SOCK_CLOEXEC|SOCK_NONBLOCK);
    if (channel<0) return errno==EINTR || errno==EAGAIN || errno==ECONNABORTED;
    g_unix_fd_add(channel,WATCH,frame,NULL);
    return G_SOURCE_REMOVE;
}
int main(void) {
    if (prctl(PR_SET_PDEATHSIG,SIGTERM) || getppid()==1) return 1;
    g_set_prgname("pacific-native-accessibility");
    AtkUtilClass *util=g_type_class_ref(ATK_TYPE_UTIL);
    util->get_root=get_root;util->get_toolkit_name=toolkit;util->get_toolkit_version=version;
    items=g_ptr_array_new_with_free_func(g_object_unref);
    root=g_object_new(control_get_type(),NULL);
    atk_object_set_role(root,ATK_ROLE_APPLICATION);
    atk_object_set_name(root,"Nautica OS Native");
    if (atk_bridge_adaptor_init(NULL,NULL)) return 1;
    int kind;
    socklen_t length=sizeof kind;
    if (getsockopt(0,SOL_SOCKET,SO_TYPE,&kind,&length)<0) return 1;
    if (kind==SOCK_SEQPACKET) {
        int flags=fcntl(0,F_GETFL);
        if (flags<0 || fcntl(0,F_SETFL,flags|O_NONBLOCK)<0) return 1;
        g_unix_fd_add(0,WATCH,connect_renderer,NULL);
    } else if (kind==SOCK_DGRAM) {
        g_unix_fd_add(0,WATCH,frame,NULL);
    } else return 1;
    g_main_loop_run(g_main_loop_new(NULL,FALSE));
}
