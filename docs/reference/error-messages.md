# Error messages

This page lists the messages of Site Hygiene with cause and fix. The messages show in the log pane, in the status bar and in message boxes.

## What it does

It maps a message to its cause and to a fix.

## When to use it

Use it when a scan, a refresh or a fix does not work.

## Requirements

None.

## Messages

| Message | Where | Cause | Fix |
|---|---|---|---|
| `Open Options to set the site code and the SMS Provider, then scan.` | Status bar | The site code or the provider is empty. | Set both in **Options > Connection**. |
| `Open Options to set the site code and the SMS Provider, then refresh.` | Status bar | The same, on a Live view. | The same. |
| `ConfigurationManager module not found. Make sure that the Configuration Manager console is installed.` | Log | The console is not installed on this computer, or `SMS_ADMIN_UI_PATH` does not point to the bin\i386 folder of the console. | Install the console. If it is installed, set `SMS_ADMIN_UI_PATH` to its bin\i386 folder and start the tool again. |
| `Scan failed: Failed to connect to site <code> (SMS Provider <name>).` | Log | The tool could not connect. The module is missing, the provider is wrong or not reachable, or the account has no access. | Check the console, the provider name, the network and the role. |
| `Refresh failed: Failed to connect to site <code> (SMS Provider <name>).` | Log | The same, on a refresh. | The same. |
| `Scan failed: An error occurred. The log file has the details.` and the same text for a refresh or a fix | Log | A query raised an error. The window shows no error text. The log file has the full text. | Open the log file in the `Logs` folder. |
| `<Area> failed. The log file has the details.`, for example `Client health SQL query failed. The log file has the details.` | Log | One read or one check failed. The scan or the refresh goes on. | Open the log file in the `Logs` folder. The file has the full error text. |
| `SQL connection failed. No password is stored for ... on SQL Server <server>.` | Log | The account, the user name or the SQL Server changed, or another Windows user saved the password. | Enter the password in **Options > Connection**. |
| `SQL connection failed. SQL Server <server> saw the account ..., not the Windows account ...` | Log | Windows did not use the other account. | Check the user name, the password and the SQL Server name, or use a SQL Server login. |
| `SQL connection failed. The sign-in of the Windows account ... failed.` or `SQL Server on <server> denied the SQL Server login ...` | Log | The user name or the password is wrong, or SQL Server does not admit the account. | Correct the account. Then select **Refresh All**. |
| `Not read: the last sign-in of the site database account ... failed.` | Log | The auto-refresh timer does not repeat a refused sign-in. | Check the account, then select **Refresh All**. |
| `Scan failed.` and `Refresh failed.` | Status bar | See the log line before. | Review the log. |
| `Select at least one scan area that is not optional.` | Message box `Scan Scope` | Every area that is not optional is cleared. | Select an area. |
| `The site refused the validation of N of M content item(s)` | Log file, after **Run Fix** of DPT-04 | The site refused `VerifyPackage` for the listed package IDs. The other items were requested. | Check the listed content in **Content Status**, and the rights of the account. |
| `The service <name> is disabled on <server>. It was not changed.` | Log file, after **Run Fix** of UPD-06 | The start type of the service changed after the scan. | Find out why the service is disabled, then change the start type yourself. |
| `The pause must be a whole number of milliseconds from 0 to 60000.` | Message box `Scan` | The pause is not a number in range. | Type a whole number from 0 to 60000. |
| `Fix failed - see log.` and `Some fixes failed - see log.` | Status bar | A fix script failed on the site. | Find `Fix failed [<check>]` in the log. |
| `Run Fix refused.` followed by the reason | Log, status bar | There is no scan from this session, the scan is older than the limit, or the scan time is later than the clock. | Scan again. |
| `Fix skipped [<check>] <object>. Skipped: <reason>` | Log | The finding is no longer true, or the check before the delete could not run. | Scan again. |
| `Run Fix stopped by the user: ...` | Log | You selected **Cancel** during **Run Fix**. | Check the site, then scan again. |
| `The connection to <server> failed because of the SQL Server certificate.` | Log | This computer does not trust the certificate, or the certificate does not name the server. | Install a trusted certificate on the SQL Server. In a lab, select **Trust the SQL Server Certificate**. |
| `Scan cancelled.` and `Refresh cancelled.` | Status bar | You selected **Cancel** on the overlay. | Run again. |

The images show a scan and a refresh on a computer without the console. The window stays open, the grids stay empty and the log names the cause.

![The scan with the console missing](../images/console-missing-scan.png)

![The refresh with the console missing](../images/console-missing-refresh.png)

## Steps

1. Find the message in the table.
2. Do the fix.
3. Run the scan or the refresh again.

## Limits

- The messages are in English.

## Troubleshooting

See [Troubleshooting](../troubleshooting.md).

## Links

- [Troubleshooting](../troubleshooting.md)
- [Permissions](permissions.md)
