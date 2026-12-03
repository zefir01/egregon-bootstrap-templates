{
  local _cluster_role(name, rules, labels=null, wave=null) = {
    apiVersion: 'rbac.authorization.k8s.io/v1',
    kind: 'ClusterRole',
    metadata: {
      name: name,
      [if labels != null then 'labels']: labels,
      [if wave != null then 'annotations']: {
        'argocd.argoproj.io/sync-wave': std.toString(wave),
      },
    },
    rules: rules,
  },
  cluster_role:: _cluster_role,
  local _configMap = function(name, data, annotations={}, namespace=null, wave=null) {
    apiVersion: 'v1',
    kind: 'ConfigMap',
    metadata: {
      name: name,
      [if namespace != null then 'namespace']: namespace,
      annotations: annotations + if wave != null then {
        'argocd.argoproj.io/sync-wave': std.toString(wave),
      } else {},
    },
    data: data,
  },
  configMap:: _configMap,
  local _role = function(name, rules, namespace=null, wave=null) {
    kind: 'Role',
    apiVersion: 'rbac.authorization.k8s.io/v1',
    metadata: {
      name: name,
      [if namespace != null then 'namespace']: namespace,
      [if wave != null then 'annotations']: {
        'argocd.argoproj.io/sync-wave': std.toString(wave),
      },
    },
    rules: rules,
  },
  role:: _role,

  local _roleBinding = function(name, role, sa, namespace=null, wave=null) {
    kind: 'RoleBinding',
    apiVersion: 'rbac.authorization.k8s.io/v1',
    metadata: {
      name: name,
      [if namespace != null then 'namespace']: namespace,
      [if wave != null then 'annotations']: {
        'argocd.argoproj.io/sync-wave': std.toString(wave),
      },
    },
    roleRef: {
      kind: 'Role',
      name: role,
      apiGroup: 'rbac.authorization.k8s.io',
    },
    subjects: [
      {
        kind: 'ServiceAccount',
        name: sa,
      },
    ],
  },
  roleBinding:: _roleBinding,

  local _clusterRoleBinding = function(name, role, sa, namespace, wave=null) {
    apiVersion: 'rbac.authorization.k8s.io/v1',
    kind: 'ClusterRoleBinding',
    metadata: {
      name: name,
      [if wave != null then 'annotations']: {
        'argocd.argoproj.io/sync-wave': std.toString(wave),
      },
    },
    roleRef: {
      apiGroup: 'rbac.authorization.k8s.io',
      kind: 'ClusterRole',
      name: role,
    },
    subjects: [
      {
        kind: 'ServiceAccount',
        name: sa,
        namespace: namespace,
      },
    ],
  },
  clusterRoleBinding:: _clusterRoleBinding,
}
