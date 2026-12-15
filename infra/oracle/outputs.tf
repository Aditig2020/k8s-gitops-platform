output "public_ip" {
  description = "The server's public IP."
  value       = oci_core_instance.k3s.public_ip
}

output "app_host" {
  description = "Free web address for SaveAahar. Put it in place of APP_HOST in gitops/envs/prod/saveaahar.yaml."
  value       = "saveaahar.${replace(oci_core_instance.k3s.public_ip, ".", "-")}.sslip.io"
}

output "ssh" {
  description = "Log in to the server."
  value       = "ssh ubuntu@${oci_core_instance.k3s.public_ip}"
}

output "kube_tunnel" {
  description = "Keep this running in a terminal; kubectl then talks to the server through it."
  value       = "ssh -N -L 6443:127.0.0.1:6443 ubuntu@${oci_core_instance.k3s.public_ip}"
}
