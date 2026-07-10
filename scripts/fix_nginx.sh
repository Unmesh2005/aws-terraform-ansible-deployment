#!/bin/bash
INSTANCE_ID="i-06bee7ef373ae2829"

COMMAND_ID=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name "AWS-RunShellScript" \
  --parameters '{"commands":["echo SELinux status:","getenforce","echo --- Fixing SELinux context ---","chcon -R -t httpd_sys_content_t /var/www/terraform-ansible-demo/","restorecon -R /var/www/terraform-ansible-demo/","echo --- Fixing directory permissions ---","chmod 755 /var/www /var/www/terraform-ansible-demo","chmod 644 /var/www/terraform-ansible-demo/index.html /var/www/terraform-ansible-demo/style.css","chmod 755 /var/www/terraform-ansible-demo/error","echo --- Testing ---","curl -s -o /dev/null -w %{http_code} http://localhost/","echo","curl -s http://localhost/ | head -5","echo DONE"]}' \
  --query 'Command.CommandId' \
  --output text)

echo "Command ID: $COMMAND_ID"
sleep 5

aws ssm get-command-invocation \
  --command-id "$COMMAND_ID" \
  --instance-id "$INSTANCE_ID" \
  --query '[Status, StandardOutputContent, StandardErrorContent]' \
  --output text
