package keychain

// Generic-password items in the login Keychain via Security.framework.
// Service "hw_agent", one account per secret.

import CF "core:sys/darwin/CoreFoundation"
import "core:strings"
import devlog "devlog:."

foreign import security "system:Security.framework"

SERVICE :: "hw_agent"

@(default_calling_convention = "c")
foreign security {
	kSecClass:                CF.TypeRef
	kSecClassGenericPassword: CF.TypeRef
	kSecAttrService:          CF.TypeRef
	kSecAttrAccount:          CF.TypeRef
	kSecValueData:            CF.TypeRef
	kSecReturnData:           CF.TypeRef
	kSecMatchLimit:           CF.TypeRef
	kSecMatchLimitOne:        CF.TypeRef
	SecItemCopyMatching :: proc(query: CF.TypeRef, result: ^CF.TypeRef) -> i32 ---
	SecItemAdd :: proc(attributes: CF.TypeRef, result: ^CF.TypeRef) -> i32 ---
	SecItemUpdate :: proc(query, attributes_to_update: CF.TypeRef) -> i32 ---
}

ERR_ITEM_NOT_FOUND :: -25300

@(private)
dict :: proc(keys, values: []CF.TypeRef) -> CF.TypeRef {
	assert(len(keys) == len(values))
	return CF.TypeRef(CF.DictionaryCreate(nil, cast(^rawptr)raw_data(keys), cast(^rawptr)raw_data(values), CF.Index(len(keys)), &CF.kTypeDictionaryKeyCallBacks, &CF.kTypeDictionaryValueCallBacks))
}

@(private)
cf_string :: proc(s: string) -> CF.TypeRef {
	return CF.TypeRef(CF.StringCreateWithBytes(nil, raw_data(s), CF.Index(len(s)), CF.StringEncoding(0x0800_0100), false))
}

// Returns "" when the item is missing or unreadable.
read :: proc(account: string, allocator := context.allocator) -> (string, i32) {
	service := cf_string(SERVICE)
	defer CF.Release(service)
	acct := cf_string(account)
	defer CF.Release(acct)
	query := dict(
		{kSecClass, kSecAttrService, kSecAttrAccount, kSecReturnData, kSecMatchLimit},
		{kSecClassGenericPassword, service, acct, CF.TypeRef(CF.kBooleanTrue), kSecMatchLimitOne},
	)
	defer CF.Release(query)
	result: CF.TypeRef
	status := SecItemCopyMatching(query, &result)
	if status != 0 && status != ERR_ITEM_NOT_FOUND {
		devlog.failed(devlog.global(), {feature = "keychain", operation = "read"}, {reason = "keychain item could not be read", code = status})
	}
	if status != 0 || result == nil { return "", status }
	defer CF.Release(result)
	data := cast(CF.DataRef)result
	n := int(CF.DataGetLength(data))
	return strings.clone(string((cast([^]u8)CF.DataGetBytePtr(data))[:n]), allocator), 0
}

// Add or replace the item.
write :: proc(account, secret: string) -> i32 {
	service := cf_string(SERVICE)
	defer CF.Release(service)
	acct := cf_string(account)
	defer CF.Release(acct)
	data := CF.TypeRef(CF.DataCreate(nil, raw_data(secret), CF.Index(len(secret))))
	defer CF.Release(data)
	query := dict({kSecClass, kSecAttrService, kSecAttrAccount}, {kSecClassGenericPassword, service, acct})
	defer CF.Release(query)
	update := dict({kSecValueData}, {data})
	defer CF.Release(update)
	status := SecItemUpdate(query, update)
	if status != ERR_ITEM_NOT_FOUND {
		if status != 0 {
			devlog.failed(devlog.global(), {feature = "keychain", operation = "write"}, {reason = "keychain item could not be written", code = status})
		}
		return status
	}
	attrs := dict(
		{kSecClass, kSecAttrService, kSecAttrAccount, kSecValueData},
		{kSecClassGenericPassword, service, acct, data},
	)
	defer CF.Release(attrs)
	status = SecItemAdd(attrs, nil)
	if status != 0 {
		devlog.failed(devlog.global(), {feature = "keychain", operation = "write"}, {reason = "keychain item could not be written", code = status})
	}
	return status
}
